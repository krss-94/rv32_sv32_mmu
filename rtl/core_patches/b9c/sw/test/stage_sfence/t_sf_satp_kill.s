# B9c test: satp write (same ASID, new root) as the last instruction of page A while the walk for page B is in flight; B must come from the NEW root
# EXPECT_STALE_DROP_GE 1
.section .text
.globl _start
_start:
    la    t0, mh
    csrw  mtvec, t0
    li    t0, 0x200000CF
    li    t1, 0x80011800
    sw    t0, 0(t1)
    li    t0, 0x20004801
    li    t1, 0x80011004
    sw    t0, 0(t1)
    li    t0, 0x20004C01
    li    t1, 0x80011008
    sw    t0, 0(t1)
    li    t0, 0x200000CF
    li    t1, 0x80014800
    sw    t0, 0(t1)
    li    t0, 0x20005401
    li    t1, 0x80014004
    sw    t0, 0(t1)
    li    t0, 0x20005801
    li    t1, 0x80014008
    sw    t0, 0(t1)
    li    t0, 0x200010CF
    li    t1, 0x80012000
    sw    t0, 0(t1)
    li    t0, 0x200014CF
    li    t1, 0x80012004
    sw    t0, 0(t1)
    li    t0, 0x200010CF
    li    t1, 0x80015000
    sw    t0, 0(t1)
    li    t0, 0x200018CF
    li    t1, 0x80015004
    sw    t0, 0(t1)
    li    t0, 0x80480011
    csrw  satp, t0
    sfence.vma
    li    t0, 0x1800
    csrc  mstatus, t0
    li    t0, 0x800
    csrs  mstatus, t0
    li    t0, 0x80002000
    csrw  mepc, t0
    mret
    li    x7, 0xBAD
    li    x7, 0xBAD
.org 0x2000
    addi  x10, x0, 0
    li    t0, 0x00400FE4
    jr    t0
.org 0x2100
    addi  x13, x0, 13
    ecall
.org 0x2400
.align 2
mh:
    csrr  t5, mcause
    li    t6, 9
    bne   t5, t6, fin
    beqz  x17, fin
    j     fin
fin:
    csrr  x25, mcause
    csrr  x26, mepc
    csrr  x27, mtval
    csrr  x23, mstatus
    li    t3, 0x000E19AA
    and   x23, x23, t3
    li    x31, 0x600D
done:
    j     done
.org 0x4FE4
    addi  x11, x0, 17
    li    t0, 0x80480014
    addi  x12, x0, 18
    nop
    nop
    csrw  satp, t0
.org 0x5000
    addi  x10, x0, 1
    li    t1, 0x80002100
    jr    t1
.org 0x6000
    addi  x10, x0, 2
    li    t1, 0x80002100
    jr    t1
