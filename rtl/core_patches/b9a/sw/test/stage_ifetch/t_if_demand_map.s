# B9a lockstep test (fetch-side paging): unmapped fetch faults, handler maps the page + sfence.vma, mret retries
# Page tables live in dmem (walker reads dmem). Final state compared with Spike; x31=0x600D marks the end.
.section .text
.globl _start
_start:
    la    t0, mh
    csrw  mtvec, t0
    li    s0, 0x80011000        # L1 table
    li    s1, 0x80012000        # L0 table
    li    t0, 0x200000CF        # L1[0x200]: 4 MiB identity superpage 0x80000000, V R W X A D
    li    t1, 0x800
    add   t1, s0, t1
    sw    t0, 0(t1)
    li    t0, 0x80080011        # satp: MODE=1 ASID=0 PPN=0x80011
    csrw  satp, t0
    sfence.vma
    li    t0, 0x1000
    csrc  mstatus, t0
    li    t0, 0x800
    csrs  mstatus, t0           # MPP = S
    li    t0, 0x00400000
    csrw  mepc, t0
    mret
    li    x7, 0xBAD             # wrong path after mret
    li    x7, 0xBAD
.org 0x2000
spay:                           # runs at VA 0x00400000 once mapped
    li    x10, 0x77
    addi  x10, x10, 1
    ecall
    li    x7, 0xBAD
.org 0x2400
.align 2
mh:
    csrr  x20, mcause
    li    t0, 12
    bne   x20, t0, other
    li    t0, 0x20004801        # map: L1[1] -> L0
    sw    t0, 4(s0)
    li    t0, 0x200008CF        # L0[0] -> PA 0x80002000, V R W X A D
    sw    t0, 0(s1)
    csrr  x21, mepc
    csrr  x22, mtval
    sfence.vma
    mret                        # retry the faulting fetch
other:
    csrr  x25, mcause
    csrr  x26, mepc
    csrr  x23, mstatus
    li    x24, 0x000E19AA
    and   x23, x23, x24
    li    x31, 0x600D
done:
    j     done
