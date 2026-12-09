# B8b lockstep test: ecall and illegal sret held behind iterative mul/div
.section .text
.globl _start
_start:
    la    x1, mh
    csrw  mtvec, x1
    li    x1, 1234
    li    x2, -7
    la    x3, low
    csrw  mepc, x3
    li    x5, 0x1800
    csrc  mstatus, x5
    mret
low:
    mul   x6, x1, x2
    ecall
    li    x7, 0xBAD
.align 2
mh:
    addi  x9, x9, 1
    li    x10, 2
    beq   x9, x10, second
    csrr  x11, mcause
    csrr  x12, mepc
    la    x3, low2
    csrw  mepc, x3
    mret
low2:
    div   x13, x1, x2
    sret
    li    x7, 0xBAD
second:
    rem   x14, x1, x2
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
