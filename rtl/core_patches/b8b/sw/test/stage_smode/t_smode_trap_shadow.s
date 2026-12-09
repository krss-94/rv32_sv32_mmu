# B8b lockstep test: ecall/sret/mret/illegal in a branch or jump shadow must not act
.section .text
.globl _start
_start:
    la    x1, mh
    csrw  mtvec, x1
    li    x1, 1
    beq   x1, x1, a
    ecall
    li    x7, 0xBAD
a:
    bne   x1, x0, b
    mret
    li    x7, 0xBAD
b:
    jal   x2, c
    sret
    li    x7, 0xBAD
c:
    la    x3, d
    jalr  x4, 0(x3)
    .word 0x0000200B
d:
    li    x5, 0x80010000
    sw    x1, 0(x5)
    lw    x8, 0(x5)            # load-use then taken branch over a trap
    bne   x8, x0, e
    ecall
e:
    beq   x1, x0, f            # not taken: the ecall is real
    li    x6, 0x66
    ecall
f:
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
