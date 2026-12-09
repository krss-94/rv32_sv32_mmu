# B8b lockstep test: mret/sret/sfence/CSR misuse from U and S; sfence legal in S
.section .text
.globl _start
_start:
    li    x11, 0               # x11 is set by Spike's boot ROM
    li    x13, 0
    la    x1, mh
    csrw  mtvec, x1
    li    x2, 0x1800
    csrc  mstatus, x2
    li    x2, 0x0
    csrs  mstatus, x2
    la    x3, low
    csrw  mepc, x3
    mret
    li    x4, 0xBAD            # wrong path after mret
low:
    sret                       # illegal in U
    mret                       # illegal in U
    sfence.vma                 # illegal in U
    csrr  x4, sscratch         # illegal in U
    ecall                      # switch to S via handler
in_s:
    li    x5, 0x1000
    li    x6, 3
    sfence.vma x5, x6          # legal in S
    sfence.vma                 # legal in S
    li    x7, 0x77
    mret                       # illegal in S
    csrr  x8, mstatus          # illegal in S
    li    x16, 1
    ecall                      # end
.align 2
mh:
    csrr  x10, mcause
    slli  x11, x11, 4
    add   x11, x11, x10        # cause history
    csrr  x12, mtval
    add   x13, x13, x12        # tval checksum
    csrr  x14, mepc
    li    x15, 8
    beq   x10, x15, to_s
    li    x15, 9
    beq   x10, x15, finish
    addi  x14, x14, 4
    csrw  mepc, x14
    mret
to_s:
    li    x15, 0x800
    csrs  mstatus, x15
    la    x14, in_s
    csrw  mepc, x14
    mret
finish:
    li    x31, 0x600D
done:
    j     done
