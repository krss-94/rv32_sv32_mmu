# B8b lockstep test: S handler returns to U twice with sret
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
    li    x6, 0
    ecall
    addi  x6, x6, 1
    ecall
    addi  x6, x6, 1
    .word 0x30200073           # mret in U: illegal -> M, ends test
    li    x7, 0xBAD
.align 2
sh:
    addi  x9, x9, 1
    csrr  x10, scause
    csrr  x11, sepc
    csrr  x13, sstatus
    li    x14, 0x000C0122
    and   x13, x13, x14
    addi  x15, x11, 4
    csrw  sepc, x15            # no nops: sret must see it
    sret
    li    x7, 0xBAD
.align 2
mh:
    csrr  x16, sstatus
    li    x14, 0x000C0122
    and   x16, x16, x14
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
