# B8b lockstep test: trap taken from inside the S handler (SPP=1), both returns
.section .text
.globl _start
_start:
    la    x1, mh
    csrw  mtvec, x1
    la    x1, sh
    csrw  stvec, x1
    li    x5, 0x104
    csrw  medeleg, x5
    li    x2, 0x1800
    csrc  mstatus, x2
    li    x2, 0x0
    csrs  mstatus, x2
    la    x3, low
    csrw  mepc, x3
    mret
    li    x4, 0xBAD            # wrong path after mret
low:
    ecall                      # U -> S
    li    x6, 0x66             # reached after outer sret
    .word 0x10200073           # sret in U: illegal (delegated)
    li    x7, 0xBAD
.align 2
sh:
    addi  x9, x9, 1
    csrr  x10, scause
    csrr  x12, sstatus
    li    x14, 0x000C0122
    and   x12, x12, x14
    li    x15, 1
    beq   x9, x15, outer
    li    x15, 2
    beq   x9, x15, inner
    csrr  x25, stval           # third entry: the sret in U
    li    x5, 0
    ecall                      # S -> M
outer:
    csrr  x16, sepc
    addi  x16, x16, 4
    .word 0x0000200B           # illegal inside S handler
    csrr  x17, sstatus         # after inner sret: SPP must be 0 now
    and   x17, x17, x14
    csrw  sepc, x16
    sret
inner:
    add   x18, x12, x0
    add   x19, x10, x0
    csrr  x26, sepc
    addi  x26, x26, 4
    csrw  sepc, x26
    sret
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
