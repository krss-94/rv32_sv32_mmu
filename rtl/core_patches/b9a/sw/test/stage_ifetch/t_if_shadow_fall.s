# B9a lockstep test (fetch-side paging): not-taken branch: the fetch of the unmapped next page is real -> cause 12, mepc=mtval=0x00401000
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
    li    t0, 0x20004801        # L1[1] -> L0 table @0x80012000
    sw    t0, 4(s0)
    li    t0, 0x20000CCF       # L0[0] -> PA 0x80003000, V R W X A D ; L0[1] stays invalid
    sw    t0, 0(s1)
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
.org 0x3000
spay:                           # VA 0x00400000
    li    x10, 0x11
    j     lastbr
.org 0x3100
back:
    li    x11, 0x22
    ecall
    li    x7, 0xBAD
.org 0x3FFC
lastbr:
    bne  x0, x0, back           # last word of the page; the sequential fetch (VA 0x00401000) is unmapped
.org 0x4400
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
