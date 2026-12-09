#!/usr/bin/env python3
"""Generates sw/test/stage_dmem/*.s (B9b data-side paging tests, lockstep vs Spike).
Layout: L1 @0x80011000, L0A @0x80012000 (L1[1] -> VA 0x00400000..), L0B @0x80013000 (L1[2] -> VA 0x00800000..),
fault log @0x80010000 (s10), identity 4 MiB superpage at VA 0x80000000 (L1[0x200]).
S/U code at 0x2000, M handler at 0x2400. Handler clobbers only t3..t6 (x28..x31); checks land in x20..x22,x24,x28(no),...
"""
import os, sys
OUT = sys.argv[1] if len(sys.argv) > 1 else "."
V, R, W, X, U, A, D = 1, 2, 4, 8, 0x10, 0x40, 0x80
def leaf(pa, fl): return ((pa >> 12) << 10) | fl
PTR_A = 0x20004801   # -> 0x80012000
PTR_B = 0x20004C01   # -> 0x80013000
def IDENT(fl=0xCF): return 0x20000000 | fl

DEFAULT_FIX = "    addi  t5, t5, 4\n    csrw  mepc, t5\n"
AD_FIX = ("    srli  t5, t6, 12\n    andi  t5, t5, 0x3ff\n    slli  t5, t5, 2\n    add   t5, t5, s1\n"
          "    lw    t6, 0(t5)\n    ori   t6, t6, 0xC0\n    sw    t6, 0(t5)\n")
DEMAND_FIX = ("    li    t3, 0x%08X\n    sw    t3, 12(s0)\n"
              "    srli  t3, t6, 12\n    andi  t3, t3, 0x3ff\n    slli  t4, t3, 2\n    add   t4, t4, s3\n"
              "    slli  t3, t3, 10\n    li    t5, 0x200024C7\n    add   t3, t3, t5\n    sw    t3, 0(t4)\n") % PTR_B
CHK_REGS = [20, 21, 22, 24, 28]


def gen(name, desc, pt, scode, fix=DEFAULT_FIX, checks=(), mode="S", ident_fl=0xCF, mbody=None, extra=""):
    s = "# B9b lockstep test (data-side paging): %s\n" % desc
    s += "# Page tables live in dmem. Final state + memory trace compared with Spike; x31=0x600D marks the end.\n"
    s += ".section .text\n.globl _start\n_start:\n    la    t0, mh\n    csrw  mtvec, t0\n"
    s += "    li    s0, 0x80011000\n    li    s1, 0x80012000\n    li    s3, 0x80013000\n    li    s10, 0x80010000\n"
    s += "    li    t0, 0x%08X\n    li    t1, 0x800\n    add   t1, s0, t1\n    sw    t0, 0(t1)\n" % IDENT(ident_fl)
    for (base, off, val) in pt:
        s += "    li    t0, 0x%08X\n    sw    t0, %d(%s)\n" % (val, off, base)
    s += "    li    t0, 0x80080011\n    csrw  satp, t0\n    sfence.vma\n"
    if mbody is None:
        s += "    li    t0, 0x1800\n    csrc  mstatus, t0\n"
        if mode == "S":
            s += "    li    t0, 0x800\n    csrs  mstatus, t0\n"
        s += "    li    t0, 0x80002000\n    csrw  mepc, t0\n    mret\n    li    x7, 0xBAD\n    li    x7, 0xBAD\n"
        s += ".org 0x2000\n" + scode
    else:
        s += mbody
    s += ".org 0x2400\n.align 2\nmh:\n"
    s += ("    csrr  t5, mcause\n    li    t6, 8\n    beq   t5, t6, fin\n    li    t6, 9\n    beq   t5, t6, fin\n"
          "    li    t6, 11\n    beq   t5, t6, fin\n")
    s += ("    csrr  t6, mtval\n    sw    t5, 0(s10)\n    sw    t6, 4(s10)\n    csrr  t5, mepc\n"
          "    sw    t5, 8(s10)\n    addi  s10, s10, 12\n")
    s += fix + "    mret\nfin:\n    csrr  x25, mcause\n    csrr  x26, mepc\n    csrr  x27, mtval\n"
    s += "    csrr  x23, mstatus\n    li    t3, 0x000E19AA\n    and   x23, x23, t3\n"
    for i, pa in enumerate(checks):
        s += "    li    t3, 0x%08X\n    lw    x%d, 0(t3)\n" % (pa, CHK_REGS[i])
    s += "    li    x31, 0x600D\ndone:\n    j     done\n" + extra
    open(os.path.join(OUT, name + ".s"), "w").write(s)


# ---- 1. remap 4K, byte/half widths, load-use
gen("t_dt_remap4k", "S-mode loads/stores through remapped 4K pages (all widths, load-use)",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, 0xC7)), ("s1", 4, leaf(0x80005000, 0xC7))],
    """    li    s2, 0x00400000
    li    t0, 0x11223344
    sw    t0, 0(s2)
    lw    x10, 0(s2)
    addi  x11, x10, 1
    li    t1, 0x55
    sb    t1, 5(s2)
    lb    x12, 5(s2)
    lbu   x13, 5(s2)
    lh    x14, 2(s2)
    li    t2, 0x00401000
    sw    x11, 8(t2)
    lw    x15, 8(t2)
    sh    x11, 12(t2)
    lhu   x16, 12(t2)
    ecall
""", checks=(0x80004000, 0x80004004, 0x80005008))

# ---- 2. superpage data
gen("t_dt_super", "S-mode data through a 4 MiB superpage (VA 0x00800000 -> PA 0x80000000)",
    [("s0", 8, 0x200000C7)],
    """    li    s2, 0x00804000
    li    t0, 0xCAFE0001
    sw    t0, 0(s2)
    lw    x10, 0(s2)
    li    t1, 0x0081F000
    sw    t0, 4(t1)
    lw    x11, 4(t1)
    lb    x12, 0(s2)
    ecall
""", checks=(0x80004000, 0x8001F004))

# ---- 3. fault matrix
gen("t_dt_faults", "load/store faults: RO store, X-only load +/- MXR, reserved W!R, invalid L1, misaligned superpage; no memory change",
    [("s0", 4, PTR_A), ("s0", 16, 0x200004C7),
     ("s1", 0, leaf(0x80004000, V | R | A)), ("s1", 4, leaf(0x80005000, 0xC7)),
     ("s1", 8, leaf(0x80006000, V | X | A)), ("s1", 12, leaf(0x80007000, V | W | A | D))],
    """    li    s2, 0x00400000
    lw    x10, 0(s2)
    li    t0, 0xAAAA5555
    sw    t0, 0(s2)
    sb    t0, 1(s2)
    lw    x11, 0(s2)
    li    t1, 0x00401000
    sw    t0, 0(t1)
    lw    x12, 0(t1)
    li    t1, 0x00402000
    lw    x13, 0(t1)
    li    t2, 0x80000
    csrs  sstatus, t2
    lw    x14, 0(t1)
    csrc  sstatus, t2
    li    t1, 0x00403000
    lw    x15, 0(t1)
    sw    t0, 0(t1)
    li    t1, 0x00C00000
    lw    x16, 0(t1)
    sw    t0, 0(t1)
    li    t1, 0x01000000
    lw    x17, 0(t1)
    sw    t0, 4(t1)
    ecall
""", checks=(0x80004000, 0x80005000, 0x80006000))

# ---- 4. S-mode vs U page, SUM toggling on cached entries
gen("t_dt_perm_su", "S-mode access to U page: fault without SUM (also on a cached entry), ok with SUM",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, 0xD7)), ("s1", 4, leaf(0x80005000, 0xC7))],
    """    li    s2, 0x00400000
    li    t0, 0x600DBEEF
    lw    x10, 0(s2)
    sw    t0, 0(s2)
    li    t2, 0x40000
    csrs  sstatus, t2
    sw    t0, 0(s2)
    lw    x11, 0(s2)
    li    t1, 0x00401000
    sw    t0, 8(t1)
    lw    x12, 8(t1)
    csrc  sstatus, t2
    lw    x13, 0(s2)
    sw    t0, 4(s2)
    lw    x14, 8(t1)
    ecall
""", checks=(0x80004000, 0x80004004, 0x80005008))

# ---- 5. U mode
gen("t_dt_perm_u", "U-mode: U page read/write ok; S page load/store fault",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, 0xD7)), ("s1", 4, leaf(0x80005000, 0xC7))],
    """    li    s2, 0x00400000
    li    t0, 0x12345678
    sw    t0, 0(s2)
    lw    x10, 0(s2)
    li    t1, 0x00401000
    lw    x11, 0(t1)
    sw    t0, 0(t1)
    lw    x12, 0(s2)
    ecall
""", mode="U", ident_fl=0xDF, checks=(0x80004000, 0x80005000))

# ---- 6. D=0 store fault, handler sets D, retry w/o sfence (D4)
gen("t_dt_d0_store", "store to D=0 page: fault 15 on cached A=1,D=0 entry and on a fresh page; handler sets D; retry w/o sfence (D4)",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, V | R | W | A)), ("s1", 4, leaf(0x80005000, V | R | W | A))],
    """    li    s2, 0x00400000
    lw    x10, 0(s2)
    li    t0, 0x0D0D0D0D
    sw    t0, 0(s2)
    lw    x11, 0(s2)
    li    t1, 0x00401000
    sw    t0, 4(t1)
    lw    x12, 4(t1)
    ecall
""", fix=AD_FIX, checks=(0x80004000, 0x80005004))

# ---- 7. A=0 load/store fault
gen("t_dt_a0_load", "load/store to A=0 pages: fault, handler sets A/D, retry succeeds w/o sfence",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, V | R | W | D)), ("s1", 4, leaf(0x80005000, V | R | W))],
    """    li    s2, 0x00400000
    lw    x10, 0(s2)
    li    t1, 0x00401000
    li    t0, 0x0A0A0A0A
    sw    t0, 0(t1)
    lw    x11, 0(t1)
    ecall
""", fix=AD_FIX, checks=(0x80004000, 0x80005000))

# ---- 8. MPRV
mp = """    li    t0, 0x1800
    csrc  mstatus, t0
    li    t0, 0x800
    csrs  mstatus, t0
    li    t0, 0x20000
    csrs  mstatus, t0
    li    s2, 0x00400000
    li    t0, 0x0B0B0B0B
    sw    t0, 0(s2)
    lw    x10, 0(s2)
    lb    x11, 1(s2)
    li    t0, 0x20000
    csrc  mstatus, t0
    li    t1, 0x80004000
    lw    x12, 0(t1)
    li    t0, 0x1800
    csrs  mstatus, t0
    li    t0, 0x20000
    csrs  mstatus, t0
    lw    x13, 0(t1)
    li    t0, 0x1800
    csrc  mstatus, t0
    li    t0, 0x800
    csrs  mstatus, t0
    li    t2, 0x00401000
    lw    x14, 0(t2)
    li    t0, 0x0C0C0C0C
    sw    t0, 0(t2)
    lw    x15, 0(t2)
    ecall
"""
gen("t_dt_mprv", "M-mode MPRV=1: translated via MPP=S, MPP=M untranslated, store fault to RO page taken in M",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, 0xC7)), ("s1", 4, leaf(0x80005000, V | R | A))],
    "", mbody=mp, checks=(0x80004000, 0x80005000))

# ---- 9. branch/jump shadow
gen("t_dt_shadow", "wrong-path loads/stores in the shadow of a taken branch/jal/jalr never trap; one real fault is precise",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, 0xC7))],
    """    li    s2, 0x00C00000
    beq   x0, x0, L1
    lw    x5, 0(s2)
    sw    x5, 0(s2)
L1: jal   x1, L2
    lw    x6, 0(s2)
    sw    x6, 0(s2)
L2: la    t0, L3
    jalr  x0, 0(t0)
    lw    x7, 0(s2)
L3: li    x10, 0x77
    lw    x8, 0(s2)
    li    x11, 0x78
    ecall
""", checks=(0x80004000,))

# ---- 10. younger instructions squashed by a MEM fault
gen("t_dt_squash_young", "an older load fault squashes every younger EX action: CSR write, store, mul, div, taken branch, jal, sfence",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, 0xC7))],
    """    li    s2, 0x00C00000
    li    s4, 0x00400000
    li    x6, 0x5A
    li    x9, 3
    li    x8, 5
    li    x12, 0x100
    li    x14, 1
    lw    x5, 0(s2)
    csrrw x13, sscratch, x6
    lw    x5, 0(s2)
    mul   x8, x8, x9
    lw    x5, 0(s2)
    div   x12, x12, x9
    lw    x5, 0(s2)
    sw    x6, 0(s4)
    lw    x5, 0(s2)
    beq   x0, x0, T1
    li    x14, 0xBAD
T1: lw    x5, 0(s2)
    jal   x15, T2
    li    x14, 0xBAD
T2: lw    x5, 0(s2)
    sfence.vma
    lw    x5, 0(s2)
    addi  x16, x16, 1
    sw    x16, 4(s4)
    lw    x5, 0(s2)
    ecall
""", checks=(0x80004000, 0x80004004))

# ---- 11. muldiv next to DTLB misses
gen("t_dt_muldiv_miss", "mul/div adjacent to DTLB misses (load-use into mul, mul right after store, miss store then div)",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, 0xC7)), ("s1", 4, leaf(0x80005000, 0xC7)), ("s1", 8, leaf(0x80006000, 0xC7))],
    """    li    s2, 0x00400000
    li    x6, 7
    li    x7, 9
    mul   x8, x6, x7
    lw    x10, 0(s2)
    mul   x11, x10, x6
    addi  x11, x11, 100
    div   x12, x11, x7
    sw    x12, 4(s2)
    lw    x13, 4(s2)
    li    t1, 0x00401000
    lw    x14, 0(t1)
    rem   x15, x6, x7
    sw    x8, 0(t1)
    mul   x16, x8, x8
    li    t1, 0x00402000
    sw    x16, 0(t1)
    div   x17, x16, x6
    lw    x18, 0(t1)
    mulhu x19, x18, x16
    ecall
""", checks=(0x80004004, 0x80005000, 0x80006000))

# ---- 12. PTE store then immediate access
gen("t_dt_pte_store", "store a PTE then access the new mapping immediately (walker sees the just-stored PTE, no sfence)",
    [("s0", 4, PTR_A), ("s1", 0, leaf(0x80004000, 0xC7)), ("s1", 4, leaf(0x80012000, 0xC7))],
    """    li    s2, 0x00401000
    li    t0, 0x200014C7
    sw    t0, 8(s2)
    li    t1, 0x00402000
    lw    x10, 0(t1)
    li    t0, 0x0E0E0E0E
    sw    t0, 0(t1)
    li    t0, 0x200018C7
    sw    t0, 12(s2)
    li    t1, 0x00403000
    sw    t0, 4(t1)
    lw    x11, 4(t1)
    lw    x12, 0(t1)
    ecall
""", checks=(0x80005000, 0x80006004))

# ---- 13. demand mapping of data pages
gen("t_dt_demand_map", "unmapped data pages: handler maps L1[3] + L0 entry, retry (load and store) succeeds without sfence",
    [("s0", 4, PTR_A)],
    """    li    s2, 0x00C00000
    lw    x10, 0(s2)
    li    t0, 0x0F0F0F0F
    sw    t0, 4(s2)
    lw    x11, 4(s2)
    li    t1, 0x00C01000
    sw    t0, 8(t1)
    lw    x12, 8(t1)
    ecall
""", fix=DEMAND_FIX, checks=(0x80009004, 0x8000A008))

# ---- 14. I+D thrash: 5 code pages in a ring, 6 data pages
ring_pt = [("s0", 4, PTR_A), ("s0", 8, PTR_B)]
for i in range(5):
    ring_pt.append(("s1", 4 * i, leaf(0x80003000 + 0x1000 * i, 0xCF)))
for k in range(6):
    ring_pt.append(("s3", 4 * k, leaf(0x8000A000 + 0x1000 * k, 0xC7)))
ring = ""
for i in range(5):
    dk = (i * 5) % 6
    nxt = 0x00400000 + ((i + 1) % 5) * 0x1000
    ring += ".org 0x%X\n" % (0x3000 + 0x1000 * i)
    ring += ("    li    t0, 0x%08X\n    lw    t1, 0(t0)\n    add   s4, s4, t1\n    addi  s4, s4, %d\n"
             "    sw    s4, 0(t0)\n    sw    s5, 4(t0)\n    addi  s5, s5, 1\n    li    t2, 18\n"
             "    li    t3, 0x80002800\n    beq   s5, t2, 1f\n    li    t3, 0x%08X\n1:  jr    t3\n") % (
        0x00800000 + 0x1000 * dk, i + 1, nxt)
ring_s = "    li    s4, 1\n    li    s5, 0\n    li    t3, 0x00400000\n    jr    t3\n"
gen("t_dt_hammer", "I+D TLB thrash: 5 code pages x 6 data pages in a ring (4-entry TLBs): fetch and data walks contend",
    ring_pt, ring_s, checks=(0x8000A000, 0x8000B004, 0x8000F000), extra=".org 0x2800\n    ecall\n" + ring)

# ---- 15. EX-stage control flow / traps / CSR / sfence while the older MEM op waits for a walk
pt15 = [("s0", 4, PTR_A)] + [("s1", 4 * k, leaf(0x80004000 + 0x1000 * k, 0xC7)) for k in range(8)]
gen("t_dt_miss_ex_ctl", "EX holds jal/branch/jalr/illegal/csrrw/sfence while the older load waits for a DTLB walk (EX must wait, then act once)",
    pt15,
    """    li    s2, 0x00400000
    li    x6, 0x77
    la    t0, A3
    lw    x10, 0(s2)
    jal   x1, A1
    li    x20, 0xBAD
A1: li    t1, 0x00401000
    lw    x11, 0(t1)
    beq   x0, x0, A2
    li    x20, 0xBAD
A2: li    t1, 0x00402000
    lw    x12, 0(t1)
    jalr  x2, 0(t0)
    li    x20, 0xBAD
A3: li    t1, 0x00403000
    lw    x13, 0(t1)
    bne   x0, x0, A3
    li    t1, 0x00404000
    lw    x14, 0(t1)
    mret
    li    t1, 0x00405000
    lw    x15, 0(t1)
    csrrw x17, sscratch, x6
    li    t1, 0x00406000
    lw    x16, 0(t1)
    sfence.vma
    lw    x18, 0(t1)
    li    t1, 0x00407000
    sw    x6, 0(t1)
    jal   x29, A4
    li    x20, 0xBAD
A4: lw    x21, 0(t1)
    ecall
""", checks=(0x80004000, 0x80007000))

# ---- 16. overlap variant: a missing load right before the page-end jr, so the wrong-path fetch crosses into the next
#          page (ITLB miss / unmapped page fetch-fault) while the data walk runs
ring2 = ""
for i in range(5):
    da = (i * 5) % 6
    db = (i * 5 + 3) % 6
    nxt = 0x00400000 + ((i + 1) % 5) * 0x1000
    base = 0x3000 + 0x1000 * i
    ring2 += ".org 0x%X\n" % base
    ring2 += ("    li    t0, 0x%08X\n    lw    t1, 0(t0)\n    add   s4, s4, t1\n    addi  s4, s4, %d\n    sw    s4, 0(t0)\n"
              "    addi  s5, s5, 1\n    li    t2, 18\n    li    t3, 0x%08X\n    li    t4, 0x%08X\n    bne   s5, t2, 2f\n"
              "    li    t3, 0x80002800\n2:  j     3f\n") % (0x00800000 + 0x1000 * da, i + 1, nxt, 0x00800000 + 0x1000 * db)
    ring2 += ".org 0x%X\n3:  lw    t6, 0(t4)\n    jr    t3\n" % (base + 0xFF8)
gen("t_dt_hammer2", "I/D walk overlap: a missing load right before a page-end jr; wrong-path fetch crosses into the next (or an unmapped) page",
    ring_pt, ring_s, checks=(0x8000A000, 0x8000B004, 0x8000F000), extra=".org 0x2800\n    ecall\n" + ring2)
print("generated", OUT)
