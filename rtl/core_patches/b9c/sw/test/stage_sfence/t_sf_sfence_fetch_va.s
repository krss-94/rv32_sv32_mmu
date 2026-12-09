# B9c test: code page B cached in the ITLB, OS remaps it, sfence.vma VA,ASID, call B again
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
    li    t0, 0x200010CF
    li    t1, 0x80012000
    sw    t0, 0(t1)
    li    t0, 0x200014CF
    li    t1, 0x80012004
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
    li    s2, 0x00401000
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
.org 0x2400
.align 2
mh:
    csrr  t5, mcause
    li    t6, 9
    bne   t5, t6, fin
    beqz  x17, fin
    li    t6, 1
    beq   x17, t6, svc1
    j     fin
svc1:
    li    t3, 0x80012004
    li    t4, 0x200018CF
    sw    t4, 0(t3)
    csrr  t5, mepc
    addi  t5, t5, 4
    csrw  mepc, t5
    mret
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
.org 0x5000
    addi  x10, x0, 1
    ret
.org 0x6000
    addi  x10, x0, 2
    ret
