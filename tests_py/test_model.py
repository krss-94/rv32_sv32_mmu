import sys, os, random
sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))
from model.sv32_model import *
from model.pt_gen import PageTables

ROOT = 0x80010000
SATP = (1 << 31) | (ROOT >> 12)


def mk(entries):
    mem = dict(entries)
    return lambda pa: mem.get(pa & ~3, 0)


def test_worked_example():
    # VA 0x00403ABC, root 0x80010000 (guide §1.4, but with A=1 set so Svade passes)
    l1 = ROOT + 1 * 4
    l0 = 0x80011000 + 3 * 4
    rd = mk({l1: ((0x80011000 >> 12) << 10) | PTE_V,
             l0: ((0x80200000 >> 12) << 10) | PTE_V | PTE_R | PTE_W | PTE_X | PTE_A | PTE_D})
    r = translate(0x00403ABC, LOAD, PRIV_S, SATP, rd)
    assert r.ok and r.pa == 0x80200ABC and r.reads == 2 and r.level == 0
    # the guide's literal PTE 0x200800CF has A=1 D=1 X W R V set -> same answer
    rd2 = mk({l1: 0x20004401, l0: 0x200800CF})
    r2 = translate(0x00403ABC, LOAD, PRIV_S, SATP, rd2)
    assert r2.ok and r2.pa == 0x80200ABC


def test_superpage_and_misaligned():
    rd = mk({ROOT + 4: (0x80400000 >> 12 << 10) | PTE_V | PTE_R | PTE_A})
    r = translate(0x00403ABC, LOAD, PRIV_S, SATP, rd)
    assert r.ok and r.level == 1 and r.reads == 1 and r.pa == 0x80400000 | (3 << 12) | 0xABC
    rd = mk({ROOT + 4: ((0x80400000 >> 12) + 1 << 10) | PTE_V | PTE_R | PTE_A})
    r = translate(0x00403ABC, LOAD, PRIV_S, SATP, rd)
    assert not r.ok and r.reason == "misaligned-super" and r.cause == 13


def test_fault_kinds():
    t = lambda pte, acc=LOAD, priv=PRIV_S, **k: translate(0x400000, acc, priv, SATP,
        mk({ROOT + 4: pte | 0, }), **k)
    leaf = (0x80400000 >> 12 << 10)
    assert t(0).reason == "invalid-L1"
    assert t(leaf | PTE_V | PTE_W | PTE_A | PTE_D).reason == "reserved-W-no-R"
    assert t(leaf | PTE_V | PTE_R).reason == "A=0"
    assert t(leaf | PTE_V | PTE_R | PTE_W | PTE_A, STORE).reason == "D=0-store"
    assert t(leaf | PTE_V | PTE_R | PTE_A, FETCH).reason == "no-X"
    assert t(leaf | PTE_V | PTE_R | PTE_A | PTE_U).reason == "S-access-to-U-page-no-SUM"
    assert t(leaf | PTE_V | PTE_R | PTE_A | PTE_U, sum_=1).ok
    assert t(leaf | PTE_V | PTE_R | PTE_A | PTE_U | PTE_X, FETCH).reason == "S-fetch-from-U-page"
    assert t(leaf | PTE_V | PTE_R | PTE_A, priv=PRIV_U).reason == "U-access-to-S-page"
    assert t(leaf | PTE_V | PTE_X | PTE_A).reason == "no-R"
    assert t(leaf | PTE_V | PTE_X | PTE_A, mxr=1).ok
    assert t(leaf | PTE_V | PTE_R | PTE_A, STORE).cause == 15
    assert t(leaf | PTE_V | PTE_X | PTE_A, FETCH).ok


def test_nonleaf_at_l0_and_invalid_l0():
    ptr = ((0x80011000 >> 12) << 10) | PTE_V
    r = translate(0x400000, LOAD, PRIV_S, SATP, mk({ROOT + 4: ptr, 0x80011000: (0x80020 << 10) | PTE_V}))
    assert r.reason == "nonleaf-at-L0" and r.reads == 2
    r = translate(0x400000, LOAD, PRIV_S, SATP, mk({ROOT + 4: ptr}))
    assert r.reason == "invalid-L0"


def test_bare_and_mprv():
    rd = mk({})
    assert translate(0x1234, LOAD, PRIV_M, SATP, rd).pa == 0x1234
    assert translate(0x1234, LOAD, PRIV_S, 0, rd).pa == 0x1234
    # M-mode with MPRV, MPP=S: data accesses translate, fetch does not
    assert not translate(0x1234, LOAD, PRIV_M, SATP, rd, mprv=1, mpp=PRIV_S).ok
    assert translate(0x1234, FETCH, PRIV_M, SATP, rd, mprv=1, mpp=PRIV_S).ok


def test_random_tables_never_raise():
    for seed in range(50):
        pt = PageTables(seed=seed).populate()
        rd = pt.word
        for _ in range(200):
            va = pt.random_va()
            for acc in (LOAD, STORE, FETCH):
                for priv in (PRIV_U, PRIV_S):
                    r = translate(va, acc, priv, SATP, rd, sum_=random.getrandbits(1), mxr=random.getrandbits(1))
                    assert r.reads in (1, 2)
                    assert r.ok or r.cause == CAUSE[acc]
