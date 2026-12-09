# B9c test: ASID 1<->2 switches without sfence; each ASID keeps its own translation (tables static)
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
    li    t0, 0x200080CF
    li    t1, 0x80013000
    sw    t0, 0(t1)
    li    t0, 0x11110001
    li    t1, 0x80020000
    sw    t0, 0(t1)
    li    t0, 0x22220002
    li    t1, 0x80021000
    sw    t0, 0(t1)
    li    t0, 0x200084CF
    li    t1, 0x80016000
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
    li    s2, 0x00800000
    li    s4, 0x80480011
    li    s5, 0x80880014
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
