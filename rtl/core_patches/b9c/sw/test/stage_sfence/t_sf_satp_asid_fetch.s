# B9c test: page B executed under ASID1 (cached in the ITLB); csrw satp -> ASID2/root2 as last instruction of A; B behind it must come from root2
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
    li    s5, 0x80480011
    li    s6, 0
    li    t0, 0x00400FFC
    jr    t0
.org 0x2100
    addi  s6, s6, 1
    li    t2, 2
    beq   s6, t2, second
    mv    x11, x10
    li    s5, 0x80880014
    li    t0, 0x00400FFC
    jr    t0
second:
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
.org 0x4FFC
    csrw  satp, s5
.org 0x5000
    addi  x10, x0, 1
    li    t1, 0x80002100
    jr    t1
.org 0x6000
    addi  x10, x0, 2
    li    t1, 0x80002100
    jr    t1
