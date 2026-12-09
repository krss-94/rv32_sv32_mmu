# B8b lockstep test: CSR writes immediately followed by trap / xRET, no nops (D6)
.section .text
.globl _start
_start:
    la    x1, mh
    la    x2, sh
    li    x3, 0x100
    li    x4, 0x1800
    la    x5, low
    csrw  stvec, x2
    csrw  medeleg, x3
    csrc  mstatus, x4
    csrw  mtvec, x1
    csrw  mepc, x5
    mret
low:
    ecall                      # delegated -> sh
    li    x7, 0xBAD
after:
    li    x6, 0x66
    ecall                      # delegated -> sh second time
    li    x7, 0xBAD
.align 2
sh:
    addi  x9, x9, 1
    li    x10, 2
    beq   x9, x10, last
    la    x11, after
    csrw  sepc, x11
    sret
last:
    la    x12, in_m_ill
    csrw  sepc, x12
    csrw  sscratch, x12
    csrr  x13, sscratch
    .word 0x0000200B           # not delegated -> M
in_m_ill:
    li    x7, 0xBAD
.align 2
mh:
    li    x14, 0x1234
    csrw  mepc, x14
    csrr  x15, mepc            # reads the new value
    csrr  x20, mcause
    csrr  x22, mtval
    csrr  x25, sepc
    j     finish
finish:
    li    x31, 0x600D
done:
    j     done
