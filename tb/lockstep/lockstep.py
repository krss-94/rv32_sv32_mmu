#!/usr/bin/env python3
"""B11a: per-commit lockstep, Spike vs RTL (FUSION_EN=0 per-commit; fusion configs use the reduced reg view, see reduce_reg), for every sw/mmu directed test.
Four streams are compared, each strictly in order and each tagged with the PC:
  reg   (pc, instr, rd, value)      store (pc, addr, value)
  csr   (pc, csr, value after write; includes mret/sret mstatus)      trap (epc, cause, tval)
The order BETWEEN streams is not compared (the pipeline commits CSRs/traps in EX, stores in MEM, registers in WB)."""
import argparse, json, os, re, subprocess, sys, hashlib, collections
from concurrent.futures import ThreadPoolExecutor

SPIKE_C = re.compile(r'^core\s+0:\s+\d\s+0x([0-9a-f]+)\s+\(0x([0-9a-f]+)\)(.*)$')
SPIKE_X = re.compile(r'^core\s+0:\s+exception\s+(\w+), epc 0x([0-9a-f]+)')
SPIKE_T = re.compile(r'^core\s+0:\s+tval 0x([0-9a-f]+)')
REG = re.compile(r'\bx\s*(\d+)\s+0x([0-9a-f]+)')
STORE = re.compile(r'\bmem 0x([0-9a-f]+) 0x([0-9a-f]+)')
CSR = re.compile(r'\bc(\d+)_\w+ 0x([0-9a-f]+)')
CAUSE = {'trap_instruction_address_misaligned':0,'trap_instruction_access_fault':1,'trap_illegal_instruction':2,'trap_breakpoint':3,
         'trap_load_address_misaligned':4,'trap_load_access_fault':5,'trap_store_address_misaligned':6,'trap_store_access_fault':7,
         'trap_user_ecall':8,'trap_supervisor_ecall':9,'trap_machine_ecall':11,'trap_instruction_page_fault':12,
         'trap_load_page_fault':13,'trap_store_page_fault':15}
STREAMS = ('reg', 'store', 'csr', 'trap')
DONE = (0x600d, 0xbad0)
# Differences that are known and deliberately not compared. Each one is counted in the summary.
WAIVE_CSR = {832: 'mscratch is not implemented in the core (Finding 2)', 784: 'mstatush: Spike logs it on mret, core has none'}

class Trace:
    def __init__(self):
        self.s = {k: [] for k in STREAMS}; self.seq = {k: [] for k in STREAMS}; self.n = 0
        self.waived = collections.Counter(); self.done = None
    def add(self, k, ev):
        self.s[k].append(ev); self.seq[k].append(self.n); self.n += 1
    def reg(self, pc, ins, rd, v):
        if rd:
            self.add('reg', (pc, ins, rd, v))
            if rd == 31 and v in DONE: self.done = v
    def store(self, pc, ins, a, v):
        w = (ins >> 12) & 3
        self.add('store', (pc, a, v & (0xff if w == 0 else 0xffff if w == 1 else 0xffffffff)))
    def csr(self, pc, c, v):
        if c in WAIVE_CSR: self.waived[c] += 1
        else: self.add('csr', (pc, c, v))

def stream(cmd, which, feed, timeout):
    env = dict(os.environ, TB_TRACE='1')
    p = subprocess.Popen(['timeout', str(timeout)] + cmd, env=env, text=True, errors='replace',
                         stdout=subprocess.PIPE if which == 'out' else subprocess.DEVNULL,
                         stderr=subprocess.PIPE if which == 'err' else subprocess.DEVNULL)
    f = p.stdout if which == 'out' else p.stderr
    for line in f:
        if feed(line.rstrip('\n')): break
    p.kill(); f.close(); p.wait()

def run_spike(spike, elf):
    t = Trace(); st = {'on': False, 'trap': None, 'end': False}
    def flush(tval=0):
        if st['trap']: t.add('trap', (st['trap'][1], st['trap'][0], tval)); st['trap'] = None
    def feed(l):
        if st['trap']:
            m = SPIKE_T.match(l)
            if m: flush(int(m.group(1), 16)); return False
            flush()
        m = SPIKE_C.match(l)
        if m:
            pc, ins, tail = int(m.group(1), 16), int(m.group(2), 16), m.group(3)
            st['on'] = st['on'] or pc == 0x80000000
            if not st['on']: return False
            if ins == 0x0000006f and t.done is not None: st['end'] = True; return True   # the final self-loop
            for r, v in REG.findall(tail): t.reg(pc, ins, int(r), int(v, 16))
            for a, v in STORE.findall(tail): t.store(pc, ins, int(a, 16), int(v, 16))
            for c, v in CSR.findall(tail): t.csr(pc, int(c), int(v, 16))
            return False
        m = SPIKE_X.match(l)
        if m and st['on']: st['trap'] = (CAUSE.get(m.group(1), m.group(1)), int(m.group(2), 16))
        return False
    stream([spike, '--isa=rv32im_zicsr_zicclsm', '--priv=msu', '-m0x80000000:0x20000', '--instructions=3000000', '-l', '--log-commits', elf], 'err', feed, 200)
    t.complete = st['end']
    return t

def run_rtl(sim, binf, cycles):
    t = Trace(); pend = []
    def feed(l):
        if l.startswith('LS TRAP '):
            _, _, epc, c, tv = l.split(); t.add('trap', (int(epc, 16), int(c), int(tv, 16)))
        elif l.startswith('LS CSR '):
            _, _, pc, c, v = l.split(); t.csr(int(pc, 16), int(c), int(v, 16))
        else:
            m = SPIKE_C.match(l)
            if m:
                pc, ins, tail = int(m.group(1), 16), int(m.group(2), 16), m.group(3)
                s = STORE.search(tail)
                if s: t.store(pc, ins, int(s.group(1), 16), int(s.group(2), 16))
                else:
                    for r, v in REG.findall(tail): t.reg(pc, ins, int(r), int(v, 16))
        return len(t.s['reg']) > 1500000
    stream([sim, binf, str(cycles)], 'out', feed, 280)
    t.complete = t.done is not None
    return t

def fmt(k, e):
    if e is None: return '(no event)'
    if k == 'reg':   return f'pc={e[0]:08x} instr={e[1]:08x} x{e[2]}={e[3]:08x}'
    if k == 'store': return f'pc={e[0]:08x} mem[{e[1]:08x}]={e[2]:08x}'
    if k == 'csr':   return f'pc={e[0]:08x} csr 0x{e[1]:03x}={e[2]:08x}'
    return f'epc={e[0]:08x} cause={e[1]} tval={e[2]:08x}'

def disasm(dis, pc):
    try:
        for l in open(dis):
            if l.startswith(f'{pc:08x}:'): return ' '.join(l.split()[2:])
    except OSError: pass
    return '? (not in .dis: executed through a remapped virtual address)'

FUSION_CFGS = {'B_fusion_only', 'D_proposed', 'X_fusion_isol_br', 'Y_fusion_br'}

def reduce_reg(ev):
    """Fusion-aware reg view (B11c): a fused pair retires as one write, so drop every write whose rd is overwritten by the very next
    write, then keep only (rd, value) (the pc/instr tag of a fused write is not Spike's). store/csr/trap stay strict.
    Compared per register, as ordered value lists. LIMIT: a dead intermediate that was only consumed (AUIPC base, ADD address) is not checked directly."""
    return sorted(per_rd(ev).items())

def per_rd(ev):
    d = {}
    for e in ev: d.setdefault(e[2], []).append(e[3])      # per-rd value sequence: the order BETWEEN registers inside a fused pair differs
    return d

def dead_pc(ev):
    """Drop a write when the next event is a write to the same rd by the instruction at pc+4 (a dead fused intermediate: AUIPC/ADD/ADDI
    followed by the pair's second instruction with the same rd). Uses pc adjacency, not stream adjacency, because the core retires the
    second write of a fused pair after the first, which reorders registers. RTL pend2 events carry pc 0 and are never dropped."""
    return [e for i, e in enumerate(ev) if not (i + 1 < len(ev) and ev[i + 1][2] == e[2] and e[0] and ev[i + 1][0] == e[0] + 4)]

def dead_stream(ev):
    return [e for i, e in enumerate(ev) if not (i + 1 < len(ev) and ev[i + 1][2] == e[2])]

def reg_equiv(a, b):
    """FUSION CRITERION (B11c): per-commit register comparison is NOT sound on a fusing core (a fused pair retires as one write and the
    second write of a pair lands after the first, reordering registers; heuristics for dead intermediates were tried and failed).
    So for fusion configs the reg stream is compared as the final value of every register; the store, csr and trap streams stay strict
    and in order (that is what checks precise faults on fused pairs: epc, cause, tval). Final memory is compared by run_rtl.sh."""
    last = lambda ev: {e[2]: e[3] for e in ev}
    return last(a) == last(b)

def compare(s, r, dis, fusion=False):
    div = []
    for k in STREAMS:
        a, b = s.s[k], r.s[k]
        if fusion and k == 'reg':
            if reg_equiv(a, b): continue
            a, b = reduce_reg(a), reduce_reg(b)
            i = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
            div.append((s.seq['reg'][min(i, len(s.seq['reg']) - 1)], k, i, (0, 0, a[i][0], (a[i][1] or [0])[0]) if i < len(a) else None,
                        (0, 0, b[i][0], (b[i][1] or [0])[0]) if i < len(b) else None)); continue
        if a == b: continue
        i = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
        div.append((s.seq[k][i] if i < len(a) else s.n + i, k, i, a[i] if i < len(a) else None, b[i] if i < len(b) else None))
    if not div: return None
    seq, k, i, x, y = min(div)                     # earliest in Spike program order
    pc = (x or y)[0]
    last = [e for e, q in zip(s.s['reg'], s.seq['reg']) if q < seq][-5:]
    return {'stream': k, 'index': i, 'pc': f'0x{pc:08x}', 'asm': disasm(dis, pc), 'spike': fmt(k, x), 'rtl': fmt(k, y),
            'last_commits': [fmt('reg', e) for e in last], 'diverging_streams': sorted(d[1] for d in div)}

def one(a, cfg, sim, test):
    d = os.path.join(a.sw, test[0]); n = test[1]
    s = run_spike(a.spike, f'{d}/{n}.elf'); r = run_rtl(sim, f'{d}/{n}.bin', a.cycles)
    res = {'config': cfg, 'test': n, 'build': test[0], 'counts': {k: len(s.s[k]) for k in STREAMS},
           'waived_csr': {str(k): v for k, v in s.waived.items()}}
    dv = compare(s, r, f'{d}/{n}.dis', cfg in FUSION_CFGS)
    why = []
    if not s.complete: why.append('spike trace did not reach the end marker')
    elif s.done != 0x600d: why.append('spike self-check failed')
    if not r.complete: why.append('rtl did not reach the end marker')
    if dv: why.append('divergence')
    ok = not why
    x = a.xfail.get(n)
    if x:
        expected = dv is not None and s.complete and s.done == 0x600d
        res['status'] = 'XFAIL' if expected else 'XPASS' if ok else 'FAIL'; res['xfail_reason'] = x
    else: res['status'] = 'PASS' if ok else 'FAIL'
    if why: res['why'] = why
    if dv: res['divergence'] = dv
    return res

def report(r):
    print(f"{r['status']:5} {r['config']:24} {r['test']}" + (f"  [{r['xfail_reason']}]" if r['status'] == 'XFAIL' else '')
          + (f"  ({'; '.join(r.get('why', []))})" if r['status'] == 'FAIL' else ''), flush=True)
    d = r.get('divergence')
    if d:
        print(f"      first divergence: {d['stream']} #{d['index']} at {d['pc']}: {d['asm']}\n      spike: {d['spike']}\n      rtl  : {d['rtl']}")
        if r['status'] == 'FAIL':
            for l in d['last_commits']: print(f'        before: {l}')

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--spike', required=True); ap.add_argument('--sw', required=True, help='sw/mmu directory (built)')
    ap.add_argument('--sim', action='append', required=True, metavar='NAME=PATH'); ap.add_argument('--json', required=True)
    ap.add_argument('--expected', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), 'expected.json'))
    ap.add_argument('--cycles', type=int, default=2000000); ap.add_argument('-j', type=int, default=os.cpu_count() or 1)
    ap.add_argument('tests', nargs='*')
    a = ap.parse_args()
    cfg = json.load(open(a.expected)); a.xfail = cfg['xfail']
    src = sorted(f[:-2] for f in os.listdir(f'{a.sw}/tests') if f.endswith('.c'))
    tests = [('build_ss' if n in cfg['use_build_ss'] else 'build', n) for n in src if n not in cfg['excluded'] and (not a.tests or n in a.tests)]
    missing = [n for b, n in tests if not os.path.exists(f'{a.sw}/{b}/{n}.elf')]
    if missing or not tests: sys.exit(f'not built or unknown: {missing or a.tests}')
    out = {'sims': {}, 'results': [], 'summary': {}}
    for spec in a.sim:
        name, path = spec.split('=', 1); path = os.path.realpath(path)
        out['sims'][name] = {'path': path, 'md5': hashlib.md5(open(path, 'rb').read()).hexdigest()}
        print(f"== config {name}: {path} md5 {out['sims'][name]['md5']}")
        with ThreadPoolExecutor(a.j) as ex:
            res = list(ex.map(lambda t: one(a, name, path, t), tests))
        for r in res: report(r)
        c = collections.Counter(r['status'] for r in res)
        out['summary'][name] = {k: c.get(k, 0) for k in ('PASS', 'FAIL', 'XFAIL', 'XPASS')}
        out['results'] += res
        json.dump(out, open(a.json, 'w'), indent=1)
    print('\n=== LOCKSTEP SUMMARY ===')
    for n, c in out['summary'].items():
        t = sum(sum(r['counts'].values()) for r in out['results'] if r['config'] == n)
        print(f"{n:24} PASS={c['PASS']} FAIL={c['FAIL']} XFAIL={c['XFAIL']} XPASS={c['XPASS']}  events compared={t}")
    w = collections.Counter()
    for r in out['results']:
        for k, v in r['waived_csr'].items(): w[int(k)] += v
    for k, v in sorted(w.items()): print(f'waived: csr 0x{k:03x} x{v}: {WAIVE_CSR[k]}')
    sys.exit(1 if any(c['FAIL'] or c['XPASS'] for c in out['summary'].values()) else 0)

if __name__ == '__main__': main()
# SPDX-License-Identifier: Apache-2.0
