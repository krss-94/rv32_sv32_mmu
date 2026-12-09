# B8b lockstep test: delegated ecall U->S, then undelegated ecall S->M
.section .text
.globl _start
_start:
    la    x1, mh
    csrw  mtvec, x1
    la    x1, sh
    csrw  stvec, x1
    li    x5, 0x100
    csrw  medeleg, x5
    li    x5, 0x2
    csrs  mstatus, x5
    li    x2, 0x1800
    csrc  mstatus, x2
    li    x2, 0x0
    csrs  mstatus, x2
    la    x3, low
    csrw  mepc, x3
    mret
    li    x4, 0xBAD            # wrong path after mret
low:
    ecall
    li    x7, 0xBAD
.align 2
sh:
    csrr  x10, scause
    csrr  x11, sepc
    csrr  x12, stval
    csrr  x13, sstatus
    li    x14, 0x000C0122
    and   x13, x13, x14
    ecall                      # from S, cause 9 not delegated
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
