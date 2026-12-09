# B8b lockstep test: ecall from M-mode
.section .text
.globl _start
_start:
    la    x1, mh
    csrw  mtvec, x1
    li    x5, 0x8
    csrs  mstatus, x5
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
