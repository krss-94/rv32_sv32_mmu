# B9b lockstep test (data-side paging): wrong-path loads/stores in the shadow of a taken branch/jal/jalr never trap; one real fault is precise
# Page tables live in dmem. Final state + memory trace compared with Spike; x31=0x600D marks the end.
.section .text
.globl _start
_start:
    la    t0, mh
    csrw  mtvec, t0
    li    s0, 0x80011000
    li    s1, 0x80012000
    li    s3, 0x80013000
    li    s10, 0x80010000
    li    t0, 0x200000CF
    li    t1, 0x800
    add   t1, s0, t1
    sw    t0, 0(t1)
    li    t0, 0x20004801
    sw    t0, 4(s0)
    li    t0, 0x200010C7
    sw    t0, 0(s1)
    li    t0, 0x80080011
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
    li    s2, 0x00C00000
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
.org 0x2400
.align 2
mh:
    csrr  t5, mcause
    li    t6, 8
    beq   t5, t6, fin
    li    t6, 9
    beq   t5, t6, fin
    li    t6, 11
    beq   t5, t6, fin
    csrr  t6, mtval
    sw    t5, 0(s10)
    sw    t6, 4(s10)
    csrr  t5, mepc
    sw    t5, 8(s10)
    addi  s10, s10, 12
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
    li    t3, 0x80004000
    lw    x20, 0(t3)
    li    x31, 0x600D
done:
    j     done
