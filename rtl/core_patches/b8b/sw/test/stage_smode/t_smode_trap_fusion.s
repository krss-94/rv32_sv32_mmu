# B8b lockstep test: traps and xRET directly around fusible pairs (lui+addi, auipc+addi,
# auipc+jalr, add+lw deferred writeback, slt+bne). Same expected state with fusion on or off.
.section .text
.globl _start
_start:
    la    x1, mh
    csrw  mtvec, x1
    li    x2, 0x80010000
    li    x3, 0x5a5
    sw    x3, 0(x2)
    nop
    nop
    nop
    add   x4, x2, x0            # idiom5: add + zero-offset lw (pend2)
    lw    x5, 0(x4)
    ecall                       # 1
    lui   x6, 0x12345           # idiom1
    addi  x6, x6, 0x678
    ecall                       # 2
    auipc x7, 0                 # idiom3: auipc + jalr to an ecall
    jalr  x8, 12(x7)
    .word 0x0000200B            # shadow, must not trap
    ecall                       # 3
    slt   x9, x0, x3            # idiom4: taken, skips a trap
    bne   x9, x0, over
    ecall                       # shadow
over:
    ecall                       # 4
    li    x13, 0x600
    li    x31, 0x600D
done:
    j     done
.align 2
mh:
    addi  x20, x20, 1
    csrr  x21, mcause
    add   x22, x22, x21
    csrr  x23, mepc
    add   x24, x24, x23
    addi  x23, x23, 4
    csrw  mepc, x23
    lui   x25, 0xABCDE          # fusible pair right before mret
    addi  x25, x25, 1
    mret
