#!/usr/bin/env python3
"""B11b: seeded random programs with random Sv32 page tables, run in per-commit lockstep (Spike vs RTL).

A program is a table set (two roots, shared U/code/global regions, 4 KiB and 4 MiB leaves with random flags) plus a list of ops:
loads/stores of all widths, pointer-chasing, TLB-capacity loops, instruction fetches (incl. across a page boundary), U-mode runs,
MPRV accesses through the M service, SUM/MXR toggles, satp/ASID switches, sfence.vma in all four forms, PTE rewrites made by plain
stores in the instruction stream, L1 rewrites, ALU/mul/div filler and forward branches. Every page fault goes to the S handler in
sw/mmu/rand/rand_rt.c (skip / demand-map / fix A,D / fix permissions / toggle SUM,MXR, decided by a seeded xorshift stream).

Generator rules (a violation would be a FALSE divergence; rand_check.py re-checks them on the emitted events of every program):
  R1 every PTE rewrite is followed by an sfence.vma that covers it for every ASID the root may have cached under;
  R2 an ASID is never reused by a different root without an sfence.vma (Spike flushes its TLB on satp/sfence, the RTL does not);
  R3 L1 rewrites are followed by sfence.vma zero,zero;
  R4 no pointer PTE with U/A/D (Finding 1) unless --finding1; no mscratch; leaf PPNs only into the demand pool or pg_a..pg_c;
  R5 stores only go to pool-backed pages (4 MiB leaves are only used through the pool alias VA); accesses are naturally aligned.
Subcommands: run (default), gen, check, repro, runasm, shrink-demo (see --help)."""
import argparse, collections, copy, hashlib, json, os, random, re, shutil, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__)); REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import lockstep as LS                      # Trace / run_spike / run_rtl / compare from B11a (same comparison rules)

RAM_BASE = 0x80000000; MASK = 0xffffffff
D_REGIONS = [0x10000000, 0x10400000, 0x10800000]; S_REGIONS = [0x20000000, 0x20400000]
UV, GV, CV = 0x30000000, 0x34000000, 0x50000000; X_REGIONS = [0x60000000, 0x60400000]
U_LD, U_ST, U_JR = UV + 0x10, UV + 0x20, UV + 0x30
OFFS = [0x000, 0x004, 0x008, 0x00c, 0x010, 0x020, 0x040, 0x07c, 0x400, 0x7fc, 0x800, 0xff8, 0xffc]
CODE_OFFS = [0x000, 0x004, 0x008, 0xff8, 0xffc]
PV, PR, PW, PX, PU, PG, PA, PD = 1, 2, 4, 8, 16, 32, 64, 128
SSTATUS_SUM, SSTATUS_MXR = 1 << 18, 1 << 19
DREGS = ['s0', 's1'] + [f's{i}' for i in range(2, 12)]
MAX_BYTES = 14000                           # generated text+data budget (RAM is 128 KiB, see rand_stubs.S / link_mmu.ld)
# mock physical layout for the events/checker (the real addresses come from the linker)
MOCK_PGA, MOCK_POOL, MOCK_UPAGE = 0x80005000, 0x80010000, 0x80004000

# ---------------------------------------------------------------- instruction emitter with operand validation
REGS = {f'x{i}' for i in range(32)} | {'zero', 'ra', 'sp', 'gp', 'tp', 't0', 't1', 't2', 't3', 't4', 't5', 't6'} | \
       {f'a{i}' for i in range(8)} | {f's{i}' for i in range(12)}
FMT = {}
for m in 'add sub sll slt sltu xor srl sra or and mul mulh mulhsu mulhu div divu rem remu'.split(): FMT[m] = 'rrr'
for m in 'addi slti sltiu xori ori andi'.split(): FMT[m] = 'rri'
for m in 'slli srli srai'.split(): FMT[m] = 'rrs'
for m in 'lw lh lhu lb lbu sw sh sb jalr'.split(): FMT[m] = 'rm'
for m in 'beq bne blt bge bltu bgeu'.split(): FMT[m] = 'rrl'
FMT.update({'lui': 'ru', 'li': 'rI', 'la': 'rS', 'mv': 'rr', 'call': 'S', 'mret': '', 'csrw': 'cr', 'csrs': 'cr', 'csrc': 'cr',
            'beqz': 'rl', 'bnez': 'rl', 'sfence.vma': 'rr'})
SYM = re.compile(r'^[A-Za-z_][A-Za-z0-9_]*([+-]\d+)?$'); LBL = re.compile(r'^(\.L\d+|\d+[bf])$')

def _imm(s, lo, hi):
    v = int(s, 0)
    if not lo <= v <= hi: raise ValueError(f'immediate {s} out of range')

def validate(mn, args):
    f = FMT.get(mn)
    if f is None or len(args) != len(f): raise ValueError(f'bad instruction {mn} {args}')
    for a, c in zip(args, f):
        if c == 'r':
            if a not in REGS: raise ValueError(f'bad register {a} in {mn}')
        elif c == 'i': _imm(a, -2048, 2047)
        elif c == 's': _imm(a, 0, 31)
        elif c == 'u': _imm(a, 0, 0xfffff)
        elif c == 'I': _imm(a, -(1 << 31), MASK)
        elif c == 'S':
            if not SYM.match(a): raise ValueError(f'bad symbol {a}')
        elif c == 'l':
            if not LBL.match(a): raise ValueError(f'bad label {a}')
        elif c == 'c':
            if a not in ('satp', 'sstatus'): raise ValueError(f'bad csr {a}')
        elif c == 'm':
            m = re.match(r'^(-?\d+)\((\w+)\)$', a)
            if not m or m.group(2) not in REGS: raise ValueError(f'bad memory operand {a}')
            _imm(m.group(1), -2048, 2047)
    if mn in ('sfence.vma',) and args[1] == 'zero' and args[0] == 'zero': pass

def lint(text):
    """Re-parse every emitted instruction line and validate it (catches hand-written raw lines)."""
    for n, l in enumerate(text.splitlines(), 1):
        s = l.split('#')[0].strip()
        if not s or s.startswith('.') and not s.startswith('.L') or re.match(r'^[\w.]+:', s): continue
        mn, _, rest = s.partition(' ')
        args = [a.strip() for a in rest.split(',')] if rest.strip() else []
        if mn == 'jalr' and len(args) == 2: args = [args[0], args[1]]
        try: validate(mn, args)
        except ValueError as e: raise ValueError(f'line {n}: {l!r}: {e}')

# ---------------------------------------------------------------- random page-table content
def rflags(rng, g=False, code=False):
    r = rng.random(); f = PV
    if code:
        f |= PR | PX | PA | (PD if rng.random() < .5 else 0) if r < .62 else PX | PA if r < .72 else PX if r < .78 else \
             PR | PA | PD if r < .86 else PX | PA | PW if r < .90 else PR | PW | PA | PD
    elif r < .60: f |= PR | PW | PA | PD
    elif r < .70: f |= PR | PA | PD
    elif r < .75: f |= PX | PA | PD
    elif r < .81: f |= PR | PX | PA | PD
    elif r < .85: f |= PR | PW | PA
    elif r < .89: f |= PR | PW | PD
    elif r < .92: f |= PW | PA | PD
    elif r < .95: f |= rng.choice([0, PU, PA, PD, PA | PD])      # pointer at level 0 / reserved shapes
    elif r < .97: f = PR | PW | PA | PD | PU
    else: f = rng.getrandbits(8) & ~PV & ~PG
    if rng.random() < .30: f |= PU
    if g: f |= PG
    if rng.random() < .07: f |= rng.choice([0x100, 0x200, 0x300])   # RSW bits must be ignored
    return f & 0x3ff

def sflags(rng):
    """Flags for a 4 MiB leaf: never R=W=X=0 (that would be a pointer to the table at RAM_BASE, i.e. the code)."""
    while True:
        f = rflags(rng)
        if f & (PR | PW | PX): return f

def mock_pa(which, k): return MOCK_PGA + 4096 * (k % 3) if which else MOCK_POOL + 4096 * (k & 7)

class Layout:
    """roots[r] = {'dregs': [va..], 'pages': {va: (which,k,flags)}, 'supers': {va: (flags, misal)}}; code/glob: {page idx: (which,k,flags)}"""
    def __init__(self, rng):
        self.roots = []
        for r in range(2):
            dregs = rng.sample(D_REGIONS, 2); pages = {}
            for reg in dregs:
                for pi in rng.sample(range(16), rng.randint(3, 8)): pages[reg + 4096 * pi] = (0, rng.randrange(8), rflags(rng))
            supers = {s: (sflags(rng), rng.random() < .15) for s in S_REGIONS if rng.random() < .5}
            self.roots.append({'dregs': dregs, 'pages': pages, 'supers': supers})
        self.code = {i: (1, rng.randrange(3), rflags(rng, code=True)) for i in range(6)}
        self.glob = {i: (0, rng.randrange(8), rflags(rng, g=True)) for i in range(4)}

# ---------------------------------------------------------------- program = layout + ops
class Prog:
    def __init__(self, seed, idx, layout, ops, hseed, regs, opts):
        self.seed, self.idx, self.layout, self.ops, self.hseed, self.regs, self.opts = seed, idx, layout, ops, hseed, regs, opts
    def copy(self, ops=None, layout=None):
        return Prog(self.seed, self.idx, layout or self.layout, self.ops if ops is None else ops, self.hseed, self.regs, self.opts)

W = {'alu': 20, 'load': 18, 'store': 12, 'ptrload': 4, 'loop': 4, 'fetch': 8, 'uop': 6, 'mut0': 8, 'mut1': 2, 'sfence': 6,
     'switch': 4, 'csr': 4, 'mprv': 4, 'br': 6}
SIMPLE = ['alu', 'load', 'store', 'ptrload', 'csr', 'fetch']

def pick_target(rng, lay, store=False, allow_super=True):
    r = rng.random()
    if r < .50:
        if rng.random() < .6:
            rt = lay.roots[rng.randrange(2)]; va = rng.choice(sorted(rt['pages'])); return ('d', va & ~0x3fffff, (va >> 12) & 0x3ff)
        return ('d', rng.choice(D_REGIONS), rng.randrange(16))
    if r < .62 and allow_super: return ('s', rng.choice(S_REGIONS), rng.randrange(8))
    if r < .72: return ('g', GV, rng.randrange(5))
    if r < .80 and not store: return ('c', CV, rng.randrange(8))
    return ('x', rng.choice(X_REGIONS), rng.randrange(16))

def gen_op(rng, lay, kind, opts, depth=0):
    o = {'k': kind}
    if kind == 'alu': o['n'] = rng.randint(1, 5); o['r'] = rng.getrandbits(32)
    elif kind in ('load', 'store'):
        o['t'] = pick_target(rng, lay, kind == 'store'); o['w'] = rng.choice(('lw', 'lw', 'lh', 'lhu', 'lb', 'lbu') if kind == 'load' else ('sw', 'sw', 'sh', 'sb'))
        o['off'] = rng.choice(CODE_OFFS if o['t'][0] == 'c' else OFFS); o['adj'] = rng.getrandbits(8); o['rd'] = rng.randrange(12); o['rs'] = rng.randrange(12)
    elif kind == 'ptrload':
        o['t'] = pick_target(rng, lay, False, allow_super=False); o['w'] = rng.choice(('lw', 'lh', 'lb')); o['off'] = rng.choice(CODE_OFFS if o['t'][0] == 'c' else OFFS)
        o['adj'] = rng.getrandbits(8); o['rd'] = rng.randrange(12); o['via'] = rng.randrange(12)
    elif kind == 'loop':
        o['st'] = rng.random() < .3; o['reg'] = rng.choice(D_REGIONS + X_REGIONS); o['p0'] = rng.randrange(4); o['n'] = rng.randint(3, 12)
        o['off'] = rng.choice(OFFS[:5]); o['rd'] = rng.randrange(12)
    elif kind == 'fetch':
        if rng.random() < .2: o['sup'] = (rng.choice(S_REGIONS), rng.randrange(2)); o['pg'] = o['sup'][1]; o['off'] = rng.choice([0, 0xff8])
        else: o['pg'] = rng.randrange(8); o['off'] = rng.choice([0, 0, 0, 0xff8])
        o['rd'] = rng.randrange(12)
    elif kind == 'uop':
        o['u'] = rng.choice(('uld', 'ust', 'uft')); o['t'] = pick_target(rng, lay, o['u'] == 'ust'); o['off'] = rng.choice(OFFS); o['rd'] = rng.randrange(12); o['rs'] = rng.randrange(12)
        if o['u'] == 'uft': o['t'] = ('c', CV, rng.randrange(8)); o['off'] = rng.choice([0, 0xff8])
    elif kind == 'mut0':
        o['root'] = rng.randrange(2); rt = lay.roots[o['root']]
        reg = rng.choice(rt['dregs']) if rng.random() < .85 else rng.choice(D_REGIONS)
        o['va'] = reg + 4096 * rng.randrange(16); r = rng.random()
        o['spec'] = ('z',) if r < .12 else ('g', rng.getrandbits(32) & ~1) if r < .15 else ('p', 0, rng.randrange(8), rflags(rng))
        o['cover'] = rng.getrandbits(16)
    elif kind == 'mut1':
        o['root'] = rng.randrange(2); r = rng.random()
        if opts.get('finding1') and r < .5: o['reg'] = rng.choice(D_REGIONS); o['op'] = 4; o['fl'] = rng.choice([PU, PA, PD, PU | PA | PD])
        elif r < .5: o['reg'] = rng.choice(D_REGIONS); o['op'] = rng.choice((0, 1, 1)); o['fl'] = 0
        else: o['reg'] = rng.choice(S_REGIONS); o['op'] = rng.choice((0, 2, 2, 3)); o['fl'] = sflags(rng)
    elif kind == 'sfence':
        o['f'] = rng.choice(('all', 'va', 'asid', 'vaasid')); o['va'] = rng.choice(D_REGIONS + S_REGIONS + [CV, GV] + X_REGIONS) + 4096 * rng.randrange(16) + (rng.getrandbits(12) if rng.random() < .15 else 0)
        o['asid'] = rng.randrange(4) if rng.random() < .9 else rng.choice((0x1ff, 0x100))
    elif kind == 'switch': o['root'] = rng.randrange(2); o['asid'] = rng.randrange(4); o['cover'] = rng.getrandbits(8)
    elif kind == 'csr': o['op'] = rng.choice(('csrs', 'csrc')); o['m'] = rng.choice((SSTATUS_SUM, SSTATUS_MXR, SSTATUS_SUM | SSTATUS_MXR))
    elif kind == 'mprv':
        o['st'] = rng.random() < .4; o['mpp'] = rng.choice((0, 1, 1, 3)); o['t'] = pick_target(rng, lay, o['st']); o['off'] = rng.choice(OFFS[:7] + [0x7fc, 0x800, 0xff8, 0xffc])
        o['rd'] = rng.randrange(12); o['rs'] = rng.randrange(12)
    elif kind == 'br':
        o['c'] = rng.choice(('beq', 'bne', 'blt', 'bge', 'bltu', 'bgeu')); o['a'] = rng.randrange(12); o['b'] = rng.randrange(12)
        o['body'] = [gen_op(rng, lay, rng.choice(SIMPLE), opts, 1) for _ in range(rng.randint(1, 3))]
    return o

def gen(seed, idx, opts=None):
    """Ops are drawn from W; a rewrite is usually preceded by a touch of the same page (so a TLB entry exists) and followed by a probe of it,
    and a satp switch by a probe of a mapped page, so a missing/insufficient sfence in the RTL becomes visible as a wrong access."""
    opts = dict(opts or {}); rng = random.Random(f'b11b:{seed}:{idx}')
    lay = Layout(rng); kinds = list(W); wts = [W[k] for k in kinds]; cur = 0; ops = []
    n = rng.randint(opts.get('min_ops', 40), opts.get('max_ops', 140))
    def mem(t, store=False):
        o = gen_op(rng, lay, 'store' if store else 'load', opts); o['t'] = t; return o
    while len(ops) < n:
        o = gen_op(rng, lay, rng.choices(kinds, wts)[0], opts)
        if o['k'] == 'mut0':
            o['root'] = cur if rng.random() < .7 else 1 - cur; rt = lay.roots[o['root']]
            if rng.random() < .7 and rt['pages']: o['va'] = rng.choice(sorted(rt['pages']))
            t = ('d', o['va'] & ~0x3fffff, (o['va'] >> 12) & 0x3ff)
            if rng.random() < .6: ops.append(mem(t, rng.random() < .3))
            ops.append(o)
            for _ in range(rng.choice((0, 1, 1, 2))): ops.append(mem(t, rng.random() < .3))
            continue
        if o['k'] == 'switch':
            cur = o['root']; ops.append(o); rt = lay.roots[cur]
            for _ in range(rng.choice((0, 1, 2))): va = rng.choice(sorted(rt['pages'])); ops.append(mem(('d', va & ~0x3fffff, (va >> 12) & 0x3ff)))
            continue
        ops.append(o)
    return Prog(seed, idx, lay, ops, rng.getrandbits(32), [rng.getrandbits(32) for _ in range(12)], opts)

# ---------------------------------------------------------------- emission (text + events for rand_check)
class Emit:
    def __init__(self, prog, pool_rel=MOCK_POOL - RAM_BASE):
        self.p = prog; self.L = []; self.ev = []; self.n_ins = 0; self.lab = 0; self.ptrs = []; self.poolrel = pool_rel
        self.owners = {}; self.cur = (0, 0)
    def ins(self, mn, *a):
        validate(mn, list(a)); self.L.append(f'    {mn} ' + ', '.join(a) if a else f'    {mn}')
        self.n_ins += {'li': 2, 'la': 2, 'call': 2}.get(mn, 1)
    def label(self, s): self.L.append(f'{s}:')
    def newlab(self): self.lab += 1; return f'.L{self.lab}'
    def hexs(self, v): return hex(v & MASK)

    # --- addresses
    def va_num(self, t, off):
        k, base, i = t
        if k == 's': return base + self.poolrel + 4096 * i + off
        return base + 4096 * i + off
    def load_va(self, reg, t, off, scratch='t1'):
        """reg = VA of target t at byte offset off (full address)."""
        k, base, i = t
        if k == 's':
            self.ins('la', reg, '__demand_pool'); self.ins('li', scratch, self.hexs(base - RAM_BASE + 4096 * i + off)); self.ins('add', reg, reg, scratch)
        else: self.ins('li', reg, self.hexs(base + 4096 * i + off))
    def split(self, off, w, adj):
        off += (adj % (4 // w)) * w                    # natural alignment inside the initialised word
        hi = 0x800 if off >= 0x800 else 0
        return hi, off - hi, off

    def access(self, acc, mode, va):  self.ev.append(('acc', acc, mode, va & MASK))
    def sfence(self, va, asid):
        if va is None and asid is None: self.ins('sfence.vma', 'zero', 'zero')
        elif asid is None: self.ins('li', 't0', self.hexs(va)); self.ins('sfence.vma', 't0', 'zero')
        elif va is None: self.ins('li', 't1', str(asid)); self.ins('sfence.vma', 'zero', 't1')
        else: self.ins('li', 't0', self.hexs(va)); self.ins('li', 't1', str(asid)); self.ins('sfence.vma', 't0', 't1')
        self.ev.append(('sfence', va, asid))

    # --- ops
    def op(self, o):
        getattr(self, 'op_' + o['k'])(o)
    def d(self, i): return DREGS[i % 12]
    def op_alu(self, o):
        r = random.Random(o['r']); rr = ['add', 'sub', 'sll', 'slt', 'sltu', 'xor', 'srl', 'sra', 'or', 'and', 'mul', 'mul', 'mulh', 'mulhsu', 'mulhu', 'div', 'divu', 'rem', 'remu']
        for _ in range(o['n']):
            c = r.random(); rd, a, b = (self.d(r.randrange(12)) for _ in range(3))
            if c < .45: self.ins(r.choice(rr), rd, a, b)
            elif c < .70: self.ins(r.choice(('addi', 'slti', 'sltiu', 'xori', 'ori', 'andi')), rd, a, str(r.randint(-2048, 2047)))
            elif c < .85: self.ins(r.choice(('slli', 'srli', 'srai')), rd, a, str(r.randrange(32)))
            else: self.ins('lui', rd, str(r.getrandbits(20)))
    def op_load(self, o):
        t = o['t']; w = {'lw': 4, 'lh': 2, 'lhu': 2, 'lb': 1, 'lbu': 1}[o['w']]; hi, imm, off = self.split(o['off'], w, o['adj'])
        self.load_va('t0', t, hi, 't1')
        self.ins(o['w'], self.d(o['rd']), f'{imm}(t0)'); self.access('ld', 'S', self.va_num(t, off))
    def op_store(self, o):
        t = o['t']; w = {'sw': 4, 'sh': 2, 'sb': 1}[o['w']]; hi, imm, off = self.split(o['off'], w, o['adj'])
        self.load_va('t0', t, hi, 't1'); self.ins(o['w'], self.d(o['rs']), f'{imm}(t0)'); self.access('st', 'S', self.va_num(t, off))
    def op_ptrload(self, o):
        t = o['t']; w = {'lw': 4, 'lh': 2, 'lb': 1}[o['w']]; hi, imm, off = self.split(o['off'], w, o['adj'])
        self.ptrs.append(self.va_num(t, hi) & MASK); self.ins('la', 't1', f'rp_ptrs+{4 * (len(self.ptrs) - 1)}'); self.ins('lw', 't0', '0(t1)')
        self.ins(o['w'], self.d(o['rd']), f'{imm}(t0)'); self.access('ld', 'S', self.va_num(t, off))
    def op_loop(self, o):
        l = self.newlab(); base = o['reg'] + 4096 * o['p0']
        self.ins('li', 't3', str(o['n'])); self.ins('li', 't4', self.hexs(base + o['off'])); self.label(l)
        if o['st']: self.ins('sw', self.d(o['rd']), '0(t4)')
        else: self.ins('lw', self.d(o['rd']), '0(t4)')
        self.ins('addi', 't4', 't4', '2047'); self.ins('addi', 't4', 't4', '2047'); self.ins('addi', 't4', 't4', '2')   # stride 4096
        self.ins('addi', 't3', 't3', '-1'); self.ins('bnez', 't3', l)
        for j in range(o['n']): self.access('st' if o['st'] else 'ld', 'S', base + o['off'] + 4096 * j)
    def op_fetch(self, o):
        if 'sup' in o:
            reg, k = o['sup']; self.ins('la', 't0', 'pg_a'); self.ins('li', 't1', self.hexs(reg - RAM_BASE + 4096 * k + o['off'])); self.ins('add', 't0', 't0', 't1')
            va = reg + (MOCK_PGA - RAM_BASE) + 4096 * k + o['off']
        else: va = CV + 4096 * o['pg'] + o['off']; self.ins('li', 't0', self.hexs(va))
        self.ins('jalr', 'ra', '0(t0)'); self.access('ft', 'S', va)
        if o['off'] == 0xff8: self.access('ft', 'S', va + 8)
        if o['rd'] % 3 == 0: self.ins('mv', self.d(o['rd']), 'a0')
        if o['rd'] % 3 == 1: self.ins('mv', self.d(o['rd']), 'a1')
    def op_uop(self, o):
        u, t = o['u'], o['t']
        if u == 'uft':
            va = CV + 4096 * t[2] + o['off']; self.ins('li', 'a0', self.hexs(U_JR)); self.ins('li', 'a1', self.hexs(va)); self.ins('li', 'a2', '0')
            self.access('ft', 'U', UV); self.access('ft', 'U', va)
            if o['off'] == 0xff8: self.access('ft', 'U', va + 8)
        else:
            self.ins('li', 'a0', self.hexs(U_LD if u == 'uld' else U_ST)); self.load_va('a1', t, o['off'], 't0')
            if u == 'ust': self.ins('mv', 'a2', self.d(o['rs']))
            else: self.ins('li', 'a2', '0')
            self.access('ft', 'U', UV + (0x10 if u == 'uld' else 0x20)); self.access('ld' if u == 'uld' else 'st', 'U', self.va_num(t, o['off']))
        self.ins('call', 'run_u'); self.ins('mv', self.d(o['rd']), 'a0')
    def op_mprv(self, o):
        t = o['t']; mpp = o['mpp']; off = o['off'] & ~3
        self.ins('li', 'a0', '2' if o['st'] else '1')
        if mpp == 3:                                              # M-mode physical access to the pool (translation does not apply)
            self.ins('la', 'a1', '__demand_pool'); self.ins('li', 't0', self.hexs(4096 * (t[2] & 7) + off)); self.ins('add', 'a1', 'a1', 't0')
        else: self.load_va('a1', t, off, 't0')
        self.ins('li', 'a2', str(mpp)); (self.ins('mv', 'a3', self.d(o['rs'])) if o['st'] else self.ins('li', 'a3', '0'))
        self.ins('mret')
        self.ins('mv', self.d(o['rd']), 'a0'); self.ins('mv', self.d(o['rs'] + 1), 'a1')
        if mpp != 3: self.access('st' if o['st'] else 'ld', 'S' if mpp == 1 else 'U', self.va_num(t, off))
    def cover(self, root, va, rc):
        A = sorted(a for a, r in self.owners.items() if r == root)
        opts = ['all', 'all', 'va', 'va', 'va'] + (['vaasid', 'vaasid', 'asid', 'asid'] if A else ['none'])
        c = opts[rc % len(opts)]
        if c == 'all': self.sfence(None, None)
        elif c == 'va': self.sfence(va, None)
        elif c == 'vaasid':
            for a in A: self.sfence(va, a)
        elif c == 'asid':
            for a in A: self.sfence(None, a)
    def op_mut0(self, o):
        root, va, sp = o['root'], o['va'], o['spec']
        self.ins('li', 'a0', str(root)); self.ins('li', 'a1', self.hexs(va)); self.ins('call', 'rp_l0addr'); l = self.newlab(); self.ins('beqz', 'a0', l)
        if sp[0] == 'z': self.ins('li', 't1', '0'); val = 0
        elif sp[0] == 'g': self.ins('li', 't1', self.hexs(sp[1])); val = sp[1]
        else:
            _, which, k, fl = sp
            self.ins('la', 't1', 'pg_a' if which else '__demand_pool'); self.ins('srli', 't1', 't1', '12'); self.ins('addi', 't1', 't1', str(k % 3 if which else k & 7))
            self.ins('slli', 't1', 't1', '10'); self.ins('ori', 't1', 't1', str(fl)); val = ((mock_pa(which, k) >> 12) << 10) | fl
        self.ins('sw', 't1', '0(a0)'); self.ev.append(('pte', root, va, val))
        self.cover(root, va, o['cover']); self.label(l)
    def op_mut1(self, o):
        self.ins('li', 'a0', str(o['root'])); self.ins('li', 'a1', self.hexs(o['reg'])); self.ins('li', 'a2', str(o['op'])); self.ins('li', 'a3', str(o['fl']))
        self.ins('call', 'rp_l1_op'); self.ev.append(('l1', o['root'], o['reg'], o['op'], o['fl'])); self.sfence(None, None)
    def op_sfence(self, o):
        f = o['f']; self.sfence(o['va'] if f in ('va', 'vaasid') else None, o['asid'] if f in ('asid', 'vaasid') else None)
    def op_switch(self, o):
        root, asid = o['root'], o['asid']; prev = self.owners.get(asid)
        if prev is not None and prev != root:                      # R2
            if o['cover'] % 3 == 0: self.sfence(None, None)
            else: self.sfence(None, asid)
        self.owners[asid] = root; self.cur = (root, asid)
        self.ins('li', 'a0', str(root)); self.ins('li', 'a1', str(asid)); self.ins('call', 'rp_switch'); self.ins('csrw', 'satp', 'a0'); self.ev.append(('satp', root, asid))
    def op_csr(self, o):
        self.ins('li', 't0', self.hexs(o['m'])); self.ins(o['op'], 'sstatus', 't0'); self.ev.append(('csr', o['op'], o['m']))
    def op_br(self, o):
        l = self.newlab(); self.ins(o['c'], self.d(o['a']), self.d(o['b']), l)
        for b in o['body']: self.op(b)
        self.label(l)

    def program(self):
        p = self.p; lay = p.layout; r = self.ins
        self.L += ['    .section .text', '    .option norelax', '    .globl s_main', 's_main:']
        r('call', 'rp_setup')
        def map4(root, va, spec):
            which, k, fl = spec; r('li', 'a0', str(root)); r('li', 'a1', self.hexs(va)); r('li', 'a2', str(which)); r('li', 'a3', str(k)); r('li', 'a4', str(fl)); r('call', 'rp_map4')
        for root in range(2):
            rt = lay.roots[root]
            for va in sorted(rt['pages']): map4(root, va, rt['pages'][va])
            for va in sorted(rt['supers']):
                fl, mis = rt['supers'][va]; r('li', 'a0', str(root)); r('li', 'a1', self.hexs(va)); r('li', 'a2', str(fl)); r('li', 'a3', str(int(mis))); r('call', 'rp_map_super')
        for i, spec in sorted(lay.code.items()): map4(0, CV + 4096 * i, spec)
        r('li', 'a0', self.hexs(CV)); r('call', 'rp_share_l1')
        for i, spec in sorted(lay.glob.items()): map4(0, GV + 4096 * i, spec)
        r('li', 'a0', self.hexs(GV)); r('call', 'rp_share_l1')
        for i, v in enumerate(p.regs): r('li', DREGS[i], self.hexs(v))
        self.owners[0] = 0; self.cur = (0, 0)
        r('li', 'a0', '0'); r('li', 'a1', '0'); r('call', 'rp_switch'); r('csrw', 'satp', 'a0'); self.ev.append(('satp', 0, 0)); self.sfence(None, None)
        for o in p.ops: self.op(o)
        r('la', 'a0', 'rp_name'); r('call', 'tl_done')
        self.L += ['    .section .rodata', 'rp_name: .asciz "rand"', '    .section .data', '    .balign 4', '    .globl rp_seed', f'rp_seed: .word {self.hexs(p.hseed)}',
                   'rp_ptrs:'] + [f'    .word {self.hexs(v)}' for v in self.ptrs] + ['    .word 0']
        return '\n'.join([f'# B11b program seed={p.seed} idx={p.idx} ops={len(p.ops)} opts={json.dumps(p.opts, sort_keys=True)}'] + self.L) + '\n'

    def size_bytes(self): return 4 * self.n_ins + 4 * len(self.ptrs) + 64

def emit(prog, pool_rel=MOCK_POOL - RAM_BASE):
    e = Emit(prog, pool_rel); txt = e.program(); return txt, e

def fit(prog):
    """Drop trailing ops until the program fits the size budget (deterministic)."""
    while True:
        txt, e = emit(prog)
        if e.size_bytes() <= MAX_BYTES or not prog.ops: return prog
        prog = prog.copy(prog.ops[:max(1, len(prog.ops) * 3 // 4)])

# ---------------------------------------------------------------- build
CFLAGS = ['-march=rv32im_zicsr', '-mabi=ilp32', '-O1', '-ffreestanding', '-nostdlib', '-fno-builtin', '-fno-pic', '-mno-relax', '-Wall', '-Wextra', '-Wno-implicit-function-declaration']
LDFLAGS = ['-nostartfiles', '-static', '-Wl,--no-warn-rwx-segments']

def sh(cmd, **kw):
    r = subprocess.run(cmd, capture_output=True, text=True, **kw)
    if r.returncode: raise RuntimeError(f'{" ".join(cmd[:3])}...: {(r.stderr or r.stdout).strip()[-600:]}')
    return r

class Toolchain:
    def __init__(self, cc, objcopy, objdump, work):
        self.cc, self.objcopy, self.objdump = cc, objcopy, objdump; self.dir = os.path.join(work, 'rt'); self.sw = os.path.join(REPO, 'sw/mmu'); self.objs = None
    def build_runtime(self):
        os.makedirs(self.dir, exist_ok=True); sw = self.sw
        srcs = [('crt0_mmu_ss.S', []), ('trap_s.S', []), ('pt_build.c', ['-DPT_L0_POOL=10']), ('trap_s.c', []), ('rt.c', []), ('m_svc.c', []), ('tl.c', []),
                ('rand/rand_stubs.S', []), ('rand/rand_rt.c', [])]
        jobs = []
        for s, extra in srcs:
            o = os.path.join(self.dir, s.replace('/', '_') + '.o'); jobs.append(o)
            sh([self.cc] + CFLAGS + extra + ['-c', os.path.join(sw, s), '-o', o], cwd=sw)
        self.objs = jobs
    def build(self, asm_text, out):
        os.makedirs(os.path.dirname(out), exist_ok=True); s = out + '.S'; open(s, 'w').write(asm_text)
        sh([self.cc] + CFLAGS + ['-c', s, '-o', out + '.o'])
        sh([self.cc] + CFLAGS + ['-T', os.path.join(self.sw, 'link_mmu.ld')] + LDFLAGS + ['-o', out + '.elf'] + self.objs + [out + '.o'])
        sh([self.objcopy, '-O', 'binary', out + '.elf', out + '.bin'])
    def dis(self, out):
        r = sh([self.objdump, '-d', out + '.elf']); open(out + '.dis', 'w').write(r.stdout)

# ---------------------------------------------------------------- run one program
def sig_of(dv):
    """Divergence signature used to group failures and to keep the shrinker on the same bug."""
    if not dv: return None
    st, x, y = dv['stream'], dv['spike'], dv['rtl']; kind = 'rtl missing event' if y == '(no event)' else 'rtl extra event' if x == '(no event)' else 'value mismatch'
    m = re.search(r'cause=(\d+)', x if x != '(no event)' else y)
    return f'{st}/{kind}' + (f'/cause{m.group(1)}' if st == 'trap' and m else '')

def run_prog(tc, prog, spike, sims, work, cycles, keep=False):
    """Build and run one program. Returns {'status', per-config results, 'counts', 'causes'}."""
    prog = fit(prog); txt, e = emit(prog); out = os.path.join(work, f'{prog.seed}_{prog.idx}', 'p')
    res = {'seed': prog.seed, 'idx': prog.idx, 'configs': {}, 'bytes': e.size_bytes()}
    try: tc.build(txt, out)
    except RuntimeError as ex:
        res['status'] = 'GENFAIL'; res['why'] = f'build: {ex}'; return res
    s = LS.run_spike(spike, out + '.elf'); res['counts'] = {k: len(s.s[k]) for k in LS.STREAMS}
    res['causes'] = dict(collections.Counter(t[1] for t in s.s['trap']))
    if not s.complete or s.done != 0x600d:
        res['status'] = 'GENFAIL'; res['why'] = 'spike did not finish cleanly' if not s.complete else 'spike ended with x31=BAD0 (unexpected trap)'
        res['last_trap'] = list(s.s['trap'][-1:]) ; return res
    res['status'] = 'PASS'
    for name, sim in sims.items():
        r = LS.run_rtl(sim, out + '.bin', cycles); dv = LS.compare(s, r, out + '.dis.none', name in LS.FUSION_CFGS)
        c = {'status': 'PASS'}
        if dv or not r.complete:
            tc.dis(out); dv = LS.compare(s, r, out + '.dis', name in LS.FUSION_CFGS) if dv else None
            c = {'status': 'DIV', 'sig': sig_of(dv) or 'rtl did not reach the end marker', 'divergence': dv, 'rtl_complete': r.complete}
            res['status'] = 'DIV'
        res['configs'][name] = c
    if res['status'] == 'PASS' and not keep: shutil.rmtree(os.path.dirname(out), ignore_errors=True)
    res['dir'] = os.path.dirname(out); return res

# ---------------------------------------------------------------- shrinker (ddmin over ops, then layout pages)
def shrink(tc, prog, spike, sim_name, sim, work, cycles, sig, budget=80):
    runs = [0]
    def fails(p):
        if runs[0] >= budget: return False
        runs[0] += 1; r = run_prog(tc, p, spike, {sim_name: sim}, os.path.join(work, 'shrink'), cycles)
        shutil.rmtree(os.path.join(work, 'shrink', f'{p.seed}_{p.idx}'), ignore_errors=True)
        return r['status'] == 'DIV' and r['configs'][sim_name].get('sig') == sig
    ops = list(prog.ops); n = 2
    while len(ops) >= 2 and runs[0] < budget:
        chunk = max(1, len(ops) // n); done = False
        for i in range(0, len(ops), chunk):
            cand = ops[:i] + ops[i + chunk:]
            if cand and fails(prog.copy(cand)): ops = cand; n = max(n - 1, 2); done = True; break
        if not done:
            if chunk == 1: break
            n = min(len(ops), n * 2)
    cur = prog.copy(ops)
    lay = cur.layout
    for root in range(2):                                         # drop table pages one by one
        for va in sorted(lay.roots[root]['pages']):
            l2 = copy.deepcopy(lay); del l2.roots[root]['pages'][va]
            if fails(cur.copy(layout=l2)): lay = l2; cur = cur.copy(layout=lay)
    return cur, runs[0]

# ---------------------------------------------------------------- driver
def find_tools(a):
    return Toolchain(a.cc, a.objcopy, a.objdump, a.work)

def parse_sims(specs):
    d = {}
    for s in specs: n, p = s.split('=', 1); d[n] = os.path.realpath(p)
    return d

def repro_cmd(a, seed, idx, cfg=None):
    o = ' '.join(f'--{k.replace("_", "-")}' if v is True else f'--{k.replace("_", "-")} {v}' for k, v in sorted(prog_opts(a).items()) if v)
    return f'python3 tb/lockstep/rand_prog.py repro --seed {seed} --idx {idx} {o} --spike {a.spike} ' + ' '.join(f'--sim {n}={p}' for n, p in parse_sims(a.sim).items() if cfg in (None, n))

def prog_opts(a):
    d = {}
    if a.finding1: d['finding1'] = True
    if a.max_ops != 140: d['max_ops'] = a.max_ops
    if a.min_ops != 40: d['min_ops'] = a.min_ops
    return d

def cmd_run(a):
    sims = parse_sims(a.sim); tc = find_tools(a); tc.build_runtime(); os.makedirs(a.work, exist_ok=True)
    md5 = {n: hashlib.md5(open(p, 'rb').read()).hexdigest() for n, p in sims.items()}
    for n, p in sims.items(): print(f'== sim {n}: {p} md5 {md5[n]}')
    out = {'sims': {n: {'path': p, 'md5': md5[n]} for n, p in sims.items()}, 'seeds': {}, 'failures': [], 'opts': prog_opts(a)}
    tot = collections.Counter(); events = 0; causes = collections.Counter(); sigs = collections.defaultdict(list); t0 = time.time()
    for seed in a.seeds:
        def job(i): return run_prog(tc, gen(seed, i, prog_opts(a)), a.spike, sims, a.work, a.cycles, a.keep)
        with ThreadPoolExecutor(a.j) as ex: res = list(ex.map(job, range(a.start, a.start + a.n)))
        c = collections.Counter(r['status'] for r in res)
        for r in res:
            events += sum(r.get('counts', {}).values()); causes.update({int(k): v for k, v in r.get('causes', {}).items()})
            if r['status'] != 'PASS':
                for name, cr in r['configs'].items():
                    if cr['status'] == 'DIV': sigs[(name, cr['sig'])].append((seed, r['idx']))
                if r['status'] == 'GENFAIL': sigs[('generator', r['why'][:60])].append((seed, r['idx']))
                out['failures'].append({k: v for k, v in r.items() if k != 'counts'} | {'repro': repro_cmd(a, seed, r['idx'])})
        tot.update(c); out['seeds'][str(seed)] = dict(c)
        print(f"seed {seed}: programs={len(res)} PASS={c['PASS']} DIV={c['DIV']} GENFAIL={c['GENFAIL']}   ({time.time() - t0:.0f}s)", flush=True)
        for r in res:
            if r['status'] != 'PASS': print(f"   {r['status']} seed={seed} idx={r['idx']}: " + (r.get('why') or '; '.join(f"{n}: {cr['sig']}" for n, cr in r['configs'].items() if cr['status'] == 'DIV')) + f"\n      repro: {repro_cmd(a, seed, r['idx'])}")
        json.dump(out, open(a.json, 'w'), indent=1)
    print('\n=== RANDOM LOCKSTEP SUMMARY ===')
    print(f"programs={sum(tot.values())} PASS={tot['PASS']} DIV={tot['DIV']} GENFAIL={tot['GENFAIL']}  events compared (Spike side, all streams)={events}")
    print('page-fault/ecall traps taken (Spike side), by cause: ' + ', '.join(f'{k}:{v}' for k, v in sorted(causes.items())))
    for (cfg, sg), l in sorted(sigs.items(), key=lambda kv: -len(kv[1])): print(f'  group [{cfg}] {sg}: {len(l)} programs, first {l[0]}')
    out['summary'] = {'programs': sum(tot.values()), **dict(tot), 'events': events, 'causes': dict(causes)}; json.dump(out, open(a.json, 'w'), indent=1)
    return 1 if tot['DIV'] or tot['GENFAIL'] else 0

def cmd_repro(a):
    sims = parse_sims(a.sim); tc = find_tools(a); tc.build_runtime(); prog = gen(a.seed, a.idx, prog_opts(a))
    r = run_prog(tc, prog, a.spike, sims, a.work, a.cycles, keep=True); print(json.dumps({k: v for k, v in r.items()}, indent=1, default=str)); print('files:', r.get('dir'))
    if a.shrink and r['status'] == 'DIV':
        name, cr = next((n, c) for n, c in r['configs'].items() if c['status'] == 'DIV')
        small, nruns = shrink(tc, prog, a.spike, name, sims[name], a.work, a.cycles, cr['sig'], a.shrink)
        txt, _ = emit(small); p = os.path.join(a.work, f'shrunk_{a.seed}_{a.idx}.S'); open(p, 'w').write(txt)
        print(f'shrunk {len(prog.ops)} -> {len(small.ops)} ops in {nruns} runs: {p}'); print(txt)
    return 0 if r['status'] == 'PASS' else 1

def cmd_runasm(a):
    sims = parse_sims(a.sim); tc = find_tools(a); tc.build_runtime(); out = os.path.join(a.work, 'asm', 'p'); tc.build(open(a.file).read(), out)
    s = LS.run_spike(a.spike, out + '.elf'); print('spike complete', s.complete, 'x31', hex(s.done or 0))
    for n, sim in sims.items():
        r = LS.run_rtl(sim, out + '.bin', a.cycles); tc.dis(out); dv = LS.compare(s, r, out + '.dis'); print(n, 'PASS' if not dv and r.complete else json.dumps(dv, indent=1))

def cmd_gen(a):
    os.makedirs(a.out, exist_ok=True)
    for seed in a.seeds:
        for i in range(a.start, a.start + a.n):
            txt, e = emit(fit(gen(seed, i, prog_opts(a)))); lint(txt); open(os.path.join(a.out, f'rp_{seed}_{i}.S'), 'w').write(txt)
    print(f'wrote {len(a.seeds) * a.n} programs to {a.out}')

def cmd_check(a):
    import rand_check
    bad = 0; stats = collections.Counter()
    for seed in a.seeds:
        for i in range(a.start, a.start + a.n):
            p = fit(gen(seed, i, prog_opts(a))); txt, e = emit(p); lint(txt); v = rand_check.check(p, e)
            stats['programs'] += 1; stats['bytes'] += e.size_bytes(); stats['ops'] += len(p.ops)
            for k in ('acc', 'sfence', 'pte', 'l1', 'satp', 'csr'): stats[k] += sum(1 for x in e.ev if x[0] == k)
            if v: bad += 1; print(f'seed {seed} idx {i}: ' + '; '.join(v[:3]))
    print(f'check: {stats["programs"]} programs, {bad} with violations; avg {stats["bytes"] // max(1, stats["programs"])} bytes, {stats["ops"] // max(1, stats["programs"])} ops; events: ' + ', '.join(f'{k}={stats[k]}' for k in ('acc', 'sfence', 'pte', 'l1', 'satp', 'csr')))
    return 1 if bad else 0

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('cmd', nargs='?', default='run', choices=('run', 'repro', 'runasm', 'gen', 'check'))
    ap.add_argument('file', nargs='?'); ap.add_argument('--seeds', type=int, nargs='+', default=[101, 102, 103, 104, 105]); ap.add_argument('--seed', type=int, default=101)
    ap.add_argument('--n', type=int, default=1000, help='programs per seed'); ap.add_argument('--start', type=int, default=0); ap.add_argument('--idx', type=int, default=0)
    ap.add_argument('--spike', default=os.environ.get('SPIKE', 'spike')); ap.add_argument('--sim', action='append', default=[], metavar='NAME=PATH')
    ap.add_argument('--cc', default=os.environ.get('CC', 'riscv32-unknown-elf-gcc')); ap.add_argument('--objcopy', default=os.environ.get('OBJCOPY', 'riscv32-unknown-elf-objcopy'))
    ap.add_argument('--objdump', default=os.environ.get('OBJDUMP', 'riscv32-unknown-elf-objdump')); ap.add_argument('--work', default=os.environ.get('WORK', '/tmp/rand_mmu'))
    ap.add_argument('--json', default=None); ap.add_argument('--out', default='/tmp/rand_mmu/asm'); ap.add_argument('-j', type=int, default=os.cpu_count() or 1)
    ap.add_argument('--cycles', type=int, default=2000000); ap.add_argument('--keep', action='store_true', help='keep the work dir of passing programs too')
    ap.add_argument('--finding1', action='store_true', help='positive control: also emit pointer PTEs with U/A/D (diverges until Finding 1 is fixed)')
    ap.add_argument('--max-ops', type=int, default=140); ap.add_argument('--min-ops', type=int, default=40)
    ap.add_argument('--shrink', type=int, default=0, metavar='RUNS', help='repro: delta-debug a divergence with at most RUNS runs')
    a = ap.parse_args(); a.json = a.json or os.path.join(a.work, 'rand_summary.json')
    if a.cmd in ('run', 'repro', 'runasm') and not a.sim: ap.error('give at least one --sim NAME=PATH')
    sys.exit({'run': cmd_run, 'repro': cmd_repro, 'runasm': cmd_runasm, 'gen': cmd_gen, 'check': cmd_check}[a.cmd](a))

if __name__ == '__main__': main()
# SPDX-License-Identifier: Apache-2.0
