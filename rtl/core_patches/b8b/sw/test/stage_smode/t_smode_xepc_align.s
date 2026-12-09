# B8b lockstep test: xepc/tvec WARL bits; load-fed mepc then mret
.section .text
.globl _start
_start:
    li    x1, -1
    csrw  mepc, x1
    csrr  x10, mepc
    csrw  sepc, x1
    csrr  x11, sepc
    csrw  mtvec, x1
    csrr  x12, mtvec
    csrw  stvec, x1
    csrr  x13, stvec
    la    x2, mh
    addi  x2, x2, 1            # vectored mode: exceptions still use base
    csrw  mtvec, x2
    li    x3, 0x80010000
    la    x4, tgt
    sw    x4, 0(x3)
    lw    x5, 0(x3)
    csrw  mepc, x5
    mret
    li    x7, 0xBAD
tgt:
    ecall
    li    x7, 0xBAD
.align 2
mh:
    csrr  x20, mcause
    csrr  x21, mepc
    csrr  x22, mtval
    csrr  x23, mstatus
    li    x24, 0x000E19AA
    and   x23, x23, x24
    j     finish
finish:
    li    x31, 0x600D
done:
    j     done
