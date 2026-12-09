#!/usr/bin/env python3
"""Generates sw/test/stage_sfence/*.s (B9c: satp write / sfence.vma / stale-walk tests).
Spike-compared tests are t_sf_*; self-checked tests are t_sfx_* ('# EXPECT xN=0x..' header) because Spike flushes its whole
TLB on every sfence.vma/satp write, so it cannot confirm selective flush or stale-without-sfence behaviour.
Layout (PA): root1 0x80011000 (L0A1 0x80012000 -> VA 0x00400000.., L0B1 0x80013000 -> VA 0x00800000..),
             root2 0x80014000 (L0A2 0x80015000, L0B2 0x80016000), identity 4 MiB superpage at VA 0x80000000 in both roots.
Code: M setup at 0x80000000, S body at 0x80002000 (identity), M handler 0x80002400, remapped code pages at PA 0x80004000.. .
M handler: ecall with x17==0 -> finish; x17==n -> run service n (M-mode stores, e.g. page-table edits) and return to mepc+4.
Handler clobbers only t3..t6; test code must not use t3..t6, s0, s1, s3, s10.
"""
import os, sys
OUT = sys.argv[1] if len(sys.argv) > 1 else "."
ROOT1, ROOT2 = 0x80011000, 0x80014000
L0A1, L0B1, L0A2, L0B2 = 0x80012000, 0x80013000, 0x80015000, 0x80016000
def leaf(pa, fl): return ((pa >> 12) << 10) | fl
def ptr(pa): return ((pa >> 12) << 10) | 1
RWXAD, G = 0xCF, 0x20
def satp(root, asid): return 0x80000000 | (asid << 22) | (root >> 12)
def tables(l0a1_extra=(), l0b1_extra=(), l0a2_extra=(), l0b2_extra=(), root2=True):
    pt = [(ROOT1 + 0x800, 0x200000CF), (ROOT1 + 4, ptr(L0A1)), (ROOT1 + 8, ptr(L0B1))]
    if root2: pt += [(ROOT2 + 0x800, 0x200000CF), (ROOT2 + 4, ptr(L0A2)), (ROOT2 + 8, ptr(L0B2))]
    return pt + list(l0a1_extra) + list(l0b1_extra) + list(l0a2_extra) + list(l0b2_extra)
def st(addr, val): return "    li    t3, 0x%08X\n    li    t4, 0x%08X\n    sw    t4, 0(t3)\n" % (addr, val)

def gen(name, desc, pt, body, pages="", services=None, sat0=None, expect=None, stale_drop_ge=0, cont=""):
    services = services or {}
    sat0 = sat0 if sat0 is not None else satp(ROOT1, 1)
    s = "# B9c test: %s\n" % desc
    if expect: s += "# SELFCHECK\n# EXPECT %s\n" % " ".join("x%d=0x%x" % (r, v) for r, v in expect)
    if stale_drop_ge: s += "# EXPECT_STALE_DROP_GE %d\n" % stale_drop_ge
    s += ".section .text\n.globl _start\n_start:\n    la    t0, mh\n    csrw  mtvec, t0\n"
    for a, v in pt: s += "    li    t0, 0x%08X\n    li    t1, 0x%08X\n    sw    t0, 0(t1)\n" % (v, a)
    s += "    li    t0, 0x%08X\n    csrw  satp, t0\n    sfence.vma\n" % sat0
    s += "    li    t0, 0x1800\n    csrc  mstatus, t0\n    li    t0, 0x800\n    csrs  mstatus, t0\n"
    s += "    li    t0, 0x80002000\n    csrw  mepc, t0\n    mret\n    li    x7, 0xBAD\n    li    x7, 0xBAD\n"
    s += ".org 0x2000\n" + body
    if cont: s += ".org 0x2100\n" + cont
    s += ".org 0x2400\n.align 2\nmh:\n    csrr  t5, mcause\n    li    t6, 9\n    bne   t5, t6, fin\n    beqz  x17, fin\n"
    for n in services: s += "    li    t6, %d\n    beq   x17, t6, svc%d\n" % (n, n)
    s += "    j     fin\n"
    for n, stores in services.items():
        s += "svc%d:\n" % n + "".join(st(a, v) for a, v in stores) + "    csrr  t5, mepc\n    addi  t5, t5, 4\n    csrw  mepc, t5\n    mret\n"
    s += "fin:\n    csrr  x25, mcause\n    csrr  x26, mepc\n    csrr  x27, mtval\n    csrr  x23, mstatus\n    li    t3, 0x000E19AA\n    and   x23, x23, t3\n"
    s += "    li    x31, 0x600D\ndone:\n    j     done\n"
    s += pages
    open(os.path.join(OUT, name + ".s"), "w").write(s)

def at(off, code, nops_to=None):
    """code placed so that it ENDS at page offset 0x1000 (last instruction at 0xFFC), padded with nops. off = page PA."""
    lines = [l for l in code.strip("\n").split("\n")]
    # count instructions: caller passes explicit instruction count in first token via helper below
    raise NotImplementedError
def words(i):
    if i.startswith("li "):
        v = int(i.split(",")[1], 0); lo = ((v & 0xFFF) ^ 0x800) - 0x800
        return 1 if (-2048 <= v < 2048 or (v & 0xFFF) == 0) else 2
    return 1
def tail(pa_page, insns):
    """place the instruction list so the LAST one sits at pa_page+0xFFC"""
    start = pa_page - 0x80000000 + 0x1000 - 4 * sum(words(i) for i in insns)
    return ".org 0x%X\n" % start + "".join("    %s\n" % i for i in insns)
def entry(insns, vbase=0x00400000): return vbase + 0x1000 - 4 * sum(words(i) for i in insns)
def head(pa_page, insns): return ".org 0x%X\n" % (pa_page - 0x80000000) + "".join("    %s\n" % i for i in insns)
IDENT_RET = ["li    t1, 0x80002100", "jr    t1"]       # lui+addi+jr (3 words) back to identity code

# ---- 1. satp write kills the walk of the next page (same ASID, new root; page B differs between roots)
pageA = 0x80004000; pageB1 = 0x80005000; pageB2 = 0x80006000
pt = tables(l0a1_extra=[(L0A1, leaf(pageA, RWXAD)), (L0A1 + 4, leaf(pageB1, RWXAD))],
            l0a2_extra=[(L0A2, leaf(pageA, RWXAD)), (L0A2 + 4, leaf(pageB2, RWXAD))])
ins = ["addi  x11, x0, 17", "li    t0, 0x%08X" % satp(ROOT2, 1), "addi  x12, x0, 18", "nop", "nop", "csrw  satp, t0"]
pages = tail(pageA, ins)
pages += head(pageB1, ["addi  x10, x0, 1"] + IDENT_RET) + head(pageB2, ["addi  x10, x0, 2"] + IDENT_RET)
gen("t_sf_satp_kill", "satp write (same ASID, new root) as the last instruction of page A while the walk for page B is in flight; B must come from the NEW root",
    pt, "    addi  x10, x0, 0\n    li    t0, 0x%08X\n    jr    t0\n" % entry(ins), pages, cont="    addi  x13, x0, 13\n    ecall\n", stale_drop_ge=1)

# ---- 2. sfence.vma as the last instruction of page A (walk of B in flight), B's PTE rewritten just before
pt = tables(l0a1_extra=[(L0A1, leaf(pageA, RWXAD)), (L0A1 + 4, leaf(pageB1, RWXAD))], root2=False)
ins = ["li    t1, 0x%08X" % (L0A1 + 4), "li    t2, 0x%08X" % leaf(pageB2, RWXAD), "sw    t2, 0(t1)", "nop", "sfence.vma"]
pages = tail(pageA, ins)
pages += head(pageB1, ["addi  x10, x0, 1"] + IDENT_RET) + head(pageB2, ["addi  x10, x0, 2"] + IDENT_RET)
gen("t_sf_sfence_walk", "page-table store, sfence.vma as last instruction of page A while the walk for B runs; B must use the NEW PTE",
    pt, "    li    t1, 0x80010000\n    sw    x0, 0(t1)\n    addi  x10, x0, 0\n    li    t0, 0x%08X\n    jr    t0\n" % entry(ins), pages,
    cont="    addi  x13, x0, 13\n    ecall\n", stale_drop_ge=1)

# ---- 3. trap taken while the walk of the next page is in flight (orphaned walk fills a valid entry)
pt = tables(l0a1_extra=[(L0A1, leaf(pageA, RWXAD)), (L0A1 + 4, leaf(pageB1, RWXAD))], root2=False)
ins = ["addi  x11, x0, 17", "nop", "nop", "addi  x17, x0, 2", "ecall"]
pages = tail(pageA, ins)
pages += head(pageB1, ["addi  x10, x0, 7", "addi  x17, x0, 0"] + IDENT_RET)
gen("t_sf_trap_in_walk", "ecall as the last instruction of page A while the walk for B is in flight; handler returns into B",
    pt, "    addi  x10, x0, 0\n    li    t0, 0x%08X\n    jr    t0\n" % entry(ins), pages, services={2: []}, cont="    addi  x13, x0, 13\n    ecall\n")

# ---- 4. page-table store -> sfence -> data access (data side), vs Spike
D0, D1 = 0x80020000, 0x80021000
VAD = 0x00800000
pt = tables(l0b1_extra=[(L0B1, leaf(D0, RWXAD)), (D0, 0xAAAA0001), (D1, 0xBBBB0002), (D1 + 0x1000, 0xCCCC0003)], root2=False)
body = f"""    li    s2, 0x{VAD:08X}
    li    s4, 0x{L0B1:08X}
    lw    x10, 0(s2)
    li    t0, 0x{leaf(D1, RWXAD):08X}
    sw    t0, 0(s4)
    sfence.vma
    lw    x11, 0(s2)
    li    t0, 0x{leaf(D1 + 0x1000, RWXAD):08X}
    sw    t0, 0(s4)
    sfence.vma s2, x0
    lw    x12, 0(s2)
    li    t0, 0x{leaf(D0, RWXAD):08X}
    sw    t0, 0(s4)
    li    t1, 1
    sfence.vma s2, t1
    lw    x13, 0(s2)
    ecall
"""
gen("t_sf_pt_store_sfence", "S-mode page-table store, sfence.vma (all / VA / VA+ASID forms) immediately before the access", pt, body)

# ---- 5. ASID switch without sfence (tables never change)
pt = tables(l0b1_extra=[(L0B1, leaf(D0, RWXAD)), (D0, 0x11110001), (D1, 0x22220002)], l0b2_extra=[(L0B2, leaf(D1, RWXAD))])
body = f"""    li    s2, 0x{VAD:08X}
    li    s4, 0x{satp(ROOT1, 1):08X}
    li    s5, 0x{satp(ROOT2, 2):08X}
    lw    x10, 0(s2)
    csrw  satp, s5
    lw    x11, 0(s2)
    csrw  satp, s4
    lw    x12, 0(s2)
    csrw  satp, s5
    lw    x13, 0(s2)
    csrw  satp, s4
    lw    x14, 0(s2)
    ecall
"""
gen("t_sf_asid_switch", "ASID 1<->2 switches without sfence; each ASID keeps its own translation (tables static)", pt, body)

# ---- 6. sfence.vma with VA after the OS remaps a code page (M service edits the PTE)
pt = tables(l0a1_extra=[(L0A1, leaf(pageA, RWXAD)), (L0A1 + 4, leaf(pageB1, RWXAD))], root2=False)
pages = head(pageB1, ["addi  x10, x0, 1", "ret"]) + head(pageB2, ["addi  x10, x0, 2", "ret"])
body = """    li    s2, 0x00401000
    jalr  ra, s2, 0
    mv    x11, x10
    addi  x17, x0, 1
    ecall
    addi  x17, x0, 0
    li    t1, 1
    sfence.vma s2, t1
    jalr  ra, s2, 0
    mv    x12, x10
    ecall
"""
gen("t_sf_sfence_fetch_va", "code page B cached in the ITLB, OS remaps it, sfence.vma VA,ASID, call B again", pt, body, pages,
    services={1: [(L0A1 + 4, leaf(pageB2, RWXAD))]})

# ---- 7. satp write to a new ASID/root: the instruction right behind it was already fetched via a cached old-ASID ITLB hit and must be refetched
pt = tables(l0a1_extra=[(L0A1, leaf(pageA, RWXAD)), (L0A1 + 4, leaf(pageB1, RWXAD))],
            l0a2_extra=[(L0A2, leaf(pageA, RWXAD)), (L0A2 + 4, leaf(pageB2, RWXAD))])
ins = ["csrw  satp, s5"]
pages = tail(pageA, ins) + head(pageB1, ["addi  x10, x0, 1"] + IDENT_RET) + head(pageB2, ["addi  x10, x0, 2"] + IDENT_RET)
cont = f"""    addi  s6, s6, 1
    li    t2, 2
    beq   s6, t2, second
    mv    x11, x10
    li    s5, 0x{satp(ROOT2, 2):08X}
    li    t0, 0x{entry(ins):08X}
    jr    t0
second:
    ecall
"""
gen("t_sf_satp_asid_fetch", "page B executed under ASID1 (cached in the ITLB); csrw satp -> ASID2/root2 as last instruction of A; B behind it must come from root2",
    pt, "    li    s5, 0x%08X\n    li    s6, 0\n    li    t0, 0x%08X\n    jr    t0\n" % (satp(ROOT1, 1), entry(ins)), pages, cont=cont)

# ---- 8. sfence.vma: the instruction right behind it was already fetched through a stale ITLB hit and must be refetched
pt = tables(l0a1_extra=[(L0A1, leaf(pageA, RWXAD)), (L0A1 + 4, leaf(pageB1, RWXAD))], root2=False)
ins = ["sfence.vma"]
pages = tail(pageA, ins) + head(pageB1, ["addi  x10, x0, 1"] + IDENT_RET) + head(pageB2, ["addi  x10, x0, 2"] + IDENT_RET)
cont = f"""    addi  s6, s6, 1
    li    t2, 2
    beq   s6, t2, second
    mv    x11, x10
    li    t1, 0x{L0A1 + 4:08X}
    li    t2, 0x{leaf(pageB2, RWXAD):08X}
    sw    t2, 0(t1)
    li    t0, 0x{entry(ins):08X}
    jr    t0
second:
    ecall
"""
gen("t_sf_sfence_stale_fetch", "page B cached in the ITLB, OS rewrites its PTE, sfence.vma is the last instruction of A; the already-fetched B instruction must be dropped and refetched",
    pt, "    li    s6, 0\n    li    t0, 0x%08X\n    jr    t0\n" % entry(ins), pages, cont=cont)

# ================= self-checked (stale-permitting) =================
OLD, NEW = 0x1111, 0x2222
P = [0x80020000, 0x80021000, 0x80022000]; Q = [0x80023000, 0x80024000, 0x80025000]
pts = [(P[i], 0x1000 + i) for i in range(3)] + [(Q[i], 0x2000 + i) for i in range(3)]
def pte_pages(base, targets, fl=RWXAD): return [(base + 4 * i, leaf(t, fl)) for i, t in enumerate(targets)]
ld = lambda r, i: "    li    s2, 0x%08X\n    lw    x%d, 0(s2)\n" % (VAD + 0x1000 * i, r)

# S1 stale without sfence
pt = tables(l0b1_extra=pte_pages(L0B1, P[:1]) + pts, root2=False)
body = ld(10, 0) + "    addi  x17, x0, 1\n    ecall\n    addi  x17, x0, 0\n" + ld(11, 0) + "    sfence.vma\n" + ld(12, 0) + "    ecall\n"
gen("t_sfx_stale_nosfence", "PTE changed by M with no sfence: the cached translation stays; after sfence.vma the new one is used", pt, body,
    services={1: pte_pages(L0B1, Q[:1])}, expect=[(10, 0x1000), (11, 0x1000), (12, 0x2000)])

# S2 sfence VA form is selective
pt = tables(l0b1_extra=pte_pages(L0B1, P) + pts, root2=False)
body = "".join(ld(10 + i, i) for i in range(3))
body += "    addi  x17, x0, 1\n    ecall\n    addi  x17, x0, 0\n    li    s4, 0x%08X\n    sfence.vma s4, x0\n" % VAD
body += ld(13, 0) + ld(14, 1) + ld(15, 2) + "    sfence.vma\n" + ld(16, 1) + ld(17, 2) + "    ecall\n"
body = body.replace("lw    x17, 0(s2)", "lw    x18, 0(s2)")
gen("t_sfx_form_va", "sfence.vma with VA flushes only that page; the other cached pages stay stale until sfence.vma x0,x0", pt, body,
    services={1: pte_pages(L0B1, Q)},
    expect=[(10, 0x1000), (11, 0x1001), (12, 0x1002), (13, 0x2000), (14, 0x1001), (15, 0x1002), (16, 0x2001), (18, 0x2002)])

# S3 ASID form + global page
pt = tables(l0b1_extra=[(L0B1, leaf(P[0], RWXAD)), (L0B1 + 4, leaf(P[1], RWXAD | G))] + pts, root2=False)
body = ld(10, 0) + ld(11, 1) + "    addi  x17, x0, 1\n    ecall\n    addi  x17, x0, 0\n    li    s4, 2\n    sfence.vma x0, s4\n"
body += ld(12, 0) + ld(13, 1) + "    li    s4, 1\n    sfence.vma x0, s4\n" + ld(14, 0) + ld(15, 1) + "    sfence.vma\n" + ld(16, 1) + "    ecall\n"
gen("t_sfx_asid_global", "sfence.vma x0,ASID: other ASID flushes nothing; own ASID flushes non-global only; global page survives until sfence.vma x0,x0",
    pt, body, services={1: [(L0B1, leaf(Q[0], RWXAD)), (L0B1 + 4, leaf(Q[1], RWXAD | G))]},
    expect=[(10, 0x1000), (11, 0x1001), (12, 0x1000), (13, 0x1001), (14, 0x2000), (15, 0x1001), (16, 0x2001)])

# S4 ASID switch back without sfence sees the stale entry; sfence.vma x0,asid refreshes
pt = tables(l0b1_extra=[(L0B1, leaf(P[0], RWXAD))] + pts, l0b2_extra=[(L0B2, leaf(P[1], RWXAD))])
body = f"""    li    s4, 0x{satp(ROOT1, 1):08X}
    li    s5, 0x{satp(ROOT2, 2):08X}
""" + ld(10, 0) + "    addi  x17, x0, 1\n    ecall\n    addi  x17, x0, 0\n    csrw  satp, s5\n" + ld(11, 0) + "    csrw  satp, s4\n" + ld(12, 0)
body += "    li    t1, 1\n    sfence.vma x0, t1\n" + ld(13, 0) + "    ecall\n"
gen("t_sfx_asid_stale", "ASID1 PTE edited while ASID2 runs; back on ASID1 without sfence the old entry is used, sfence.vma x0,1 refreshes it",
    pt, body, services={1: [(L0B1, leaf(Q[0], RWXAD))]}, expect=[(10, 0x1000), (11, 0x1001), (12, 0x1000), (13, 0x2000)])
