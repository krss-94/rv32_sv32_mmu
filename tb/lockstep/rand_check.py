#!/usr/bin/env python3
"""B11b: independent checker for generated programs. It replays the EVENTS of a program (satp switches, PTE/L1 rewrites, sfence.vma,
SUM/MXR toggles, accesses) against two models and reports every way the program could produce a FALSE divergence or damage itself:
  - a Sv32 TLB model that never evicts and honours sfence.vma exactly as arch_spec.md section 4 says (global entries survive
    ASID-form flushes, ASID-tagged entries survive satp writes, A/D-only failures on a hit re-walk per rule D4), compared access by
    access with a fresh walk of the page tables (what Spike sees): any difference is stale-TLB data, i.e. a missing sfence;
  - invariants: no pointer PTE with U/A/D (Finding 1) unless allowed, leaf PPNs only into the pool / pg pages, successful stores only
    reach the demand pool, successful fetches only reach the code pages.
The page-fault handler is NOT modelled (it only edits PTEs and always follows with a covering sfence, or an A/D-only change that
rule D4 makes safe), so this checks the generator's own discipline. It does not replace the lockstep run."""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, REPO); sys.path.insert(0, HERE)
from model.sv32_model import perm_check, LOAD, STORE, FETCH
import rand_prog as RP

PV, PR, PW, PX, PU, PG, PA, PD = RP.PV, RP.PR, RP.PW, RP.PX, RP.PU, RP.PG, RP.PA, RP.PD
POOL_LO, POOL_HI = RP.MOCK_POOL, RP.MOCK_POOL + 8 * 4096
PG_LO, PG_HI = RP.MOCK_PGA, RP.MOCK_PGA + 3 * 4096
ACC = {'ld': LOAD, 'st': STORE, 'ft': FETCH}

def pte(pa, fl): return ((pa >> 12) << 10) | fl

class World:
    def __init__(self, prog, allow_f1):
        self.allow_f1, self.viol = allow_f1, []
        lay = prog.layout; self.l1 = [{}, {}]; self.saved = [{}, {}]
        ident = (pte(RP.RAM_BASE, PV | PR | PW | PX | PA | PD), None)
        for r in range(2): self.l1[r][RP.RAM_BASE >> 22] = ident
        for r in range(2):
            rt = lay.roots[r]
            for va, (which, k, fl) in rt['pages'].items(): self.l0(r, va)[(va >> 12) & 0x3ff] = self.leaf(which, k, fl | PV)
            for va, (fl, mis) in rt['supers'].items(): self.l1[r][va >> 22] = (pte(RP.RAM_BASE + (0x1000 if mis else 0), fl | PV), None)
        sh = {}
        for base, items in ((RP.CV, lay.code), (RP.GV, lay.glob)):
            t = {}; sh[base] = t
            for i, (which, k, fl) in items.items(): t[i] = self.leaf(which, k, fl | PV)
            for r in range(2): self.l1[r][base >> 22] = (pte(0x80100000, PV), t)
        u = {0: pte(RP.MOCK_UPAGE, PU | PR | PX | PA | PV)}
        for r in range(2): self.l1[r][RP.UV >> 22] = (pte(0x80100000, PV), u)
        self.tlb = []; self.cur = (0, 0); self.sum = self.mxr = 0; self.n_hit_stale = 0
    def leaf(self, which, k, fl):
        v = pte(RP.mock_pa(which, k), fl); self.check_leaf(v); return v
    def check_leaf(self, v):
        if v & PV and v & (PR | PW | PX):
            pa = ((v >> 10) << 12)
            if not (POOL_LO <= pa < POOL_HI or PG_LO <= pa < PG_HI): self.viol.append(f'leaf PPN outside pool/pg pages: pte={v:#x}')
    def l0(self, r, va):
        e = self.l1[r].get(va >> 22)
        if e is None or e[1] is None:
            e = (pte(0x80100000, PV), {}); self.l1[r][va >> 22] = e
        return e[1]
    def is_ptr(self, e): return e is not None and e[0] & PV and not e[0] & (PR | PW | PX)
    # ---- translation
    def walk(self, root, va, acc, mode):
        e = self.l1[root].get(va >> 22)
        if e is None or not e[0] & PV or (e[0] & PW and not e[0] & PR): return None
        if e[0] & (PR | PX):
            if (e[0] >> 10) & 0x3ff: return None
            ok, _ = perm_check(e[0], acc, mode, self.sum, self.mxr)
            return (e[0], 1) if ok else None
        if e[0] & (PU | PA | PD): return None                      # reserved on a pointer PTE (Spike: page fault)
        p = e[1].get((va >> 12) & 0x3ff, 0)
        if not p & PV or (p & PW and not p & PR) or not p & (PR | PX): return None
        ok, _ = perm_check(p, acc, mode, self.sum, self.mxr)
        return (p, 0) if ok else None
    def pa(self, p, lvl, va): return (((p >> 20) << 22) | (va & 0x3ff000) | (va & 0xfff)) if lvl else (((p >> 10) << 12) | (va & 0xfff))
    def access(self, acc, mode, va):
        a = ACC[acc]; m = 1 if mode == 'S' else 0; root, asid = self.cur
        fresh = self.walk(root, va, a, m); res = fresh
        hit = next((e for e in self.tlb if (e['g'] or e['asid'] == asid) and e['tag'] == (va >> 22 if e['lvl'] else va >> 12)), None)
        if hit:
            ok, why = perm_check(hit['pte'], a, m, self.sum, self.mxr)
            if ok: res = (hit['pte'], hit['lvl'])
            elif why in ('A=0', 'D=0-store'): self.tlb.remove(hit)                 # rule D4: invalidate and re-walk
            else: res = None
        if not hit and fresh: self.tlb.append({'g': bool(fresh[0] & PG), 'asid': asid, 'lvl': fresh[1], 'tag': va >> 22 if fresh[1] else va >> 12, 'pte': fresh[0]})
        elif hit and res is fresh and fresh and hit not in self.tlb: self.tlb.append({'g': bool(fresh[0] & PG), 'asid': asid, 'lvl': fresh[1], 'tag': va >> 22 if fresh[1] else va >> 12, 'pte': fresh[0]})
        same = (res is None and fresh is None) or (res and fresh and self.pa(*res, va) == self.pa(*fresh, va))
        if not same: self.viol.append(f'stale TLB result: {acc} {mode} va={va:#x} root={root} asid={asid}: tlb={res and hex(self.pa(*res, va))} fresh={fresh and hex(self.pa(*fresh, va))}')
        if fresh:
            p = self.pa(*fresh, va)
            if acc == 'st' and not POOL_LO <= p < POOL_HI: self.viol.append(f'store reaches PA {p:#x} outside the demand pool (va={va:#x})')
            if acc == 'ft' and not (PG_LO <= p < PG_HI or p & ~0xfff == RP.MOCK_UPAGE): self.viol.append(f'fetch reaches PA {p:#x} outside the code pages (va={va:#x})')
            if acc == 'ld' and not RP.RAM_BASE <= p < RP.RAM_BASE + 0x20000: self.viol.append(f'load reaches PA {p:#x} outside RAM (va={va:#x})')
    # ---- state changes
    def sfence(self, va, asid):
        keep = []
        for e in self.tlb:
            hit_va = va is None or e['tag'] == (va >> 22 if e['lvl'] else va >> 12)
            hit_as = asid is None or (not e['g'] and e['asid'] == asid & 0x1ff)
            if not (hit_va and hit_as): keep.append(e)
        self.tlb = keep
    def bad_ptr(self): return [r for r in range(2) for e in self.l1[r].values() if self.is_ptr(e) and e[0] & (PU | PA | PD)]
    def l1op(self, root, va, op, fl):
        v1 = va >> 22; e = self.l1[root].get(v1)
        if self.is_ptr(e): self.saved[root][v1] = (pte(0x80100000, PV), e[1])
        if op == 0: self.l1[root].pop(v1, None)
        elif op == 1:
            if v1 in self.saved[root]: self.l1[root][v1] = self.saved[root][v1]
        elif op in (2, 3):
            v = pte(RP.RAM_BASE + (0x1000 if op == 3 else 0), (fl | PV) & 0x3ff)
            if not v & (PR | PW | PX): self.viol.append(f'4 MiB leaf without R/W/X: {v:#x}')
            self.l1[root][v1] = (v, None)
        elif op == 4 and v1 in self.saved[root]:
            s = self.saved[root][v1]; self.l1[root][v1] = (s[0] | (fl & (PU | PA | PD)), s[1])
            if not self.allow_f1: self.viol.append('pointer PTE with U/A/D emitted without --finding1')
    def pte_write(self, root, va, val):
        e = self.l1[root].get(va >> 22)
        if self.is_ptr(e): e[1][(va >> 12) & 0x3ff] = val; self.check_leaf(val)

def check(prog, emit, allow_f1=None):
    """Return a list of violations (empty = the program is safe to compare)."""
    w = World(prog, bool(prog.opts.get('finding1')) if allow_f1 is None else allow_f1)
    for ev in emit.ev:
        k = ev[0]
        if k == 'acc': w.access(ev[1], ev[2], ev[3])
        elif k == 'sfence': w.sfence(ev[1], ev[2])
        elif k == 'satp': w.cur = (ev[1], ev[2])
        elif k == 'pte': w.pte_write(ev[1], ev[2], ev[3])
        elif k == 'l1': w.l1op(ev[1], ev[2], ev[3], ev[4])
        elif k == 'csr':
            if ev[1] == 'csrs': w.sum |= bool(ev[2] & RP.SSTATUS_SUM); w.mxr |= bool(ev[2] & RP.SSTATUS_MXR)
            else:
                if ev[2] & RP.SSTATUS_SUM: w.sum = 0
                if ev[2] & RP.SSTATUS_MXR: w.mxr = 0
        if len(w.viol) >= 8: break
    return w.viol
# SPDX-License-Identifier: Apache-2.0
