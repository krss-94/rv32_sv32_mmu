# B9c test: S-mode page-table store, sfence.vma (all / VA / VA+ASID forms) immediately before the access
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
    li    t0, 0x200080CF
    li    t1, 0x80013000
    sw    t0, 0(t1)
    li    t0, 0xAAAA0001
    li    t1, 0x80020000
    sw    t0, 0(t1)
    li    t0, 0xBBBB0002
    li    t1, 0x80021000
    sw    t0, 0(t1)
    li    t0, 0xCCCC0003
    li    t1, 0x80022000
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
    li    s4, 0x80013000
    lw    x10, 0(s2)
    li    t0, 0x200084CF
    sw    t0, 0(s4)
    sfence.vma
    lw    x11, 0(s2)
    li    t0, 0x200088CF
    sw    t0, 0(s4)
    sfence.vma s2, x0
    lw    x12, 0(s2)
    li    t0, 0x200080CF
    sw    t0, 0(s4)
    li    t1, 1
    sfence.vma s2, t1
    lw    x13, 0(s2)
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
