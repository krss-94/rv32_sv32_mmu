"""B11b generator self-tests (host only, no Spike/RTL/toolchain): determinism, lint, size, discipline checker, and checker mutation controls."""
import os, sys, copy
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tb/lockstep')); sys.path.insert(0, ROOT)
import rand_prog as RP, rand_check as RC

def progs(seeds=(101, 102), n=150, **o):
    for s in seeds:
        for i in range(n):
            p = RP.fit(RP.gen(s, i, o)); txt, e = RP.emit(p); yield p, txt, e

def test_deterministic():
    assert RP.emit(RP.gen(101, 7))[0] == RP.emit(RP.gen(101, 7))[0]
    assert RP.emit(RP.gen(101, 7))[0] != RP.emit(RP.gen(101, 8))[0]

def test_lint_and_size():
    for p, txt, e in progs():
        RP.lint(txt); assert e.size_bytes() <= RP.MAX_BYTES
        import re; assert 'mscratch' not in txt and not re.search(r'\\b(x30|x31|t5|t6)\\b', txt)

def test_lint_rejects_garbage():
    for bad in ('    add s0, s1\n', '    lw s0, 4096(t0)\n', '    sfence.vma t0 zero\n', '    csrw mscratch, a0\n', '    addi s0, s1, 5000\n'):
        try: RP.lint(bad)
        except ValueError: continue
        raise AssertionError(bad)

def test_checker_clean():
    for p, txt, e in progs():
        assert RC.check(p, e) == [], (p.seed, p.idx)

def strip_after_pte(ev):
    out, drop = [], False
    for x in ev:
        if x[0] == 'pte': drop = True; out.append(x); continue
        if drop and x[0] == 'sfence': continue
        drop = False; out.append(x)
    return out

def test_checker_catches_missing_sfence_after_pte_write():
    hit = 0
    for p, txt, e in progs(n=100):
        e.ev = strip_after_pte(e.ev)
        if any('stale' in v for v in RC.check(p, e)): hit += 1
    assert hit >= 25, hit

def test_checker_catches_missing_asid_reuse_flush():
    hit = 0
    for p, txt, e in progs(n=150):
        out, prev = [], None
        for i, x in enumerate(e.ev):                       # drop the sfence that directly precedes a satp write
            if x[0] == 'satp' and out and out[-1][0] == 'sfence' and i > 40: out.pop()
            out.append(x)
        e.ev = out
        if any('stale' in v for v in RC.check(p, e)): hit += 1
    assert hit >= 5, hit

def test_checker_catches_global_wrongly_flushed_assumption():
    # an ASID-form sfence must not flush global entries: replace every (None, asid) by nothing and make sure nothing breaks for G (sanity of the model)
    p, txt, e = next(progs(n=1)); w = RC.World(p, False); w.tlb.append({'g': True, 'asid': 0, 'lvl': 0, 'tag': 1, 'pte': 0}); w.sfence(None, 0); assert w.tlb
    w.sfence(1 << 12, None); assert not w.tlb

def test_finding1_only_with_flag():
    flagged = 0
    for p, txt, e in progs(n=60, finding1=True):
        assert RC.check(p, e) == []
        flagged += bool(RC.check(p, e, allow_f1=False))
    assert flagged > 10, flagged
    for p, txt, e in progs(n=100): assert not __import__('re').search(r'li a2, 4\n    li a3, \d+\n    call rp_l1_op', txt)   # default mode never emits op 4

def test_all_op_kinds_emitted():
    kinds = set()
    for p, txt, e in progs(n=100):
        for o in p.ops: kinds.add(o['k'])
    assert kinds >= set(RP.W), set(RP.W) - kinds

if __name__ == "__main__":      # no pytest needed: python3 tests_py/test_rand_prog.py
    import traceback; f = 0
    for n, fn in sorted(globals().items()):
        if n.startswith("test_") and callable(fn):
            try: fn(); print("ok  ", n)
            except Exception: f += 1; print("FAIL", n); traceback.print_exc()
    sys.exit(1 if f else 0)
