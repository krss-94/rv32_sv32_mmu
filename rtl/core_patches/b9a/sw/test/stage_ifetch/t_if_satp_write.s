# B9a lockstep test (fetch-side paging): satp written from S-mode: refetch after the write, on and off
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
    li    t0, 0x1000
    csrc  mstatus, t0
    li    t0, 0x800
    csrs  mstatus, t0
    la    t0, spay
    csrw  mepc, t0
    mret
    li    x7, 0xBAD
spay:
    li    x10, 1
    li    t0, 0x80080011
    csrw  satp, t0              # paging on (identity): next fetch is translated
    li    x11, 2
    addi  x11, x11, 3
    sfence.vma
    li    x12, 4
    csrw  satp, x0              # back to bare
    li    x13, 5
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
