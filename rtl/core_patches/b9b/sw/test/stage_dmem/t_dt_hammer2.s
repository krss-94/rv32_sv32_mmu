# B9b lockstep test (data-side paging): I/D walk overlap: a missing load right before a page-end jr; wrong-path fetch crosses into the next (or an unmapped) page
# Page tables live in dmem. Final state + memory trace compared with Spike; x31=0x600D marks the end.
.section .text
.globl _start
_start:
    la    t0, mh
    csrw  mtvec, t0
    li    s0, 0x80011000
    li    s1, 0x80012000
    li    s3, 0x80013000
    li    s10, 0x80010000
    li    t0, 0x200000CF
    li    t1, 0x800
    add   t1, s0, t1
    sw    t0, 0(t1)
    li    t0, 0x20004801
    sw    t0, 4(s0)
    li    t0, 0x20004C01
    sw    t0, 8(s0)
    li    t0, 0x20000CCF
    sw    t0, 0(s1)
    li    t0, 0x200010CF
    sw    t0, 4(s1)
    li    t0, 0x200014CF
    sw    t0, 8(s1)
    li    t0, 0x200018CF
    sw    t0, 12(s1)
    li    t0, 0x20001CCF
    sw    t0, 16(s1)
    li    t0, 0x200028C7
    sw    t0, 0(s3)
    li    t0, 0x20002CC7
    sw    t0, 4(s3)
    li    t0, 0x200030C7
    sw    t0, 8(s3)
    li    t0, 0x200034C7
    sw    t0, 12(s3)
    li    t0, 0x200038C7
    sw    t0, 16(s3)
    li    t0, 0x20003CC7
    sw    t0, 20(s3)
    li    t0, 0x80080011
    csrw  satp, t0
    sfence.vma
    li    t0, 0x1800
    csrc  mstatus, t0
    li    t0, 0x800
    csrs  mstatus, t0
    li    t0, 0x80002000
    csrw  mepc, t0
    mret
    li    x7, 0xBAD
    li    x7, 0xBAD
.org 0x2000
    li    s4, 1
    li    s5, 0
    li    t3, 0x00400000
    jr    t3
.org 0x2400
.align 2
mh:
    csrr  t5, mcause
    li    t6, 8
    beq   t5, t6, fin
    li    t6, 9
    beq   t5, t6, fin
    li    t6, 11
    beq   t5, t6, fin
    csrr  t6, mtval
    sw    t5, 0(s10)
    sw    t6, 4(s10)
    csrr  t5, mepc
    sw    t5, 8(s10)
    addi  s10, s10, 12
    addi  t5, t5, 4
    csrw  mepc, t5
    mret
fin:
    csrr  x25, mcause
    csrr  x26, mepc
    csrr  x27, mtval
    csrr  x23, mstatus
    li    t3, 0x000E19AA
    and   x23, x23, t3
    li    t3, 0x8000A000
    lw    x20, 0(t3)
    li    t3, 0x8000B004
    lw    x21, 0(t3)
    li    t3, 0x8000F000
    lw    x22, 0(t3)
    li    x31, 0x600D
done:
    j     done
.org 0x2800
    ecall
.org 0x3000
    li    t0, 0x00800000
    lw    t1, 0(t0)
    add   s4, s4, t1
    addi  s4, s4, 1
    sw    s4, 0(t0)
    addi  s5, s5, 1
    li    t2, 18
    li    t3, 0x00401000
    li    t4, 0x00803000
    bne   s5, t2, 2f
    li    t3, 0x80002800
2:  j     3f
.org 0x3FF8
3:  lw    t6, 0(t4)
    jr    t3
.org 0x4000
    li    t0, 0x00805000
    lw    t1, 0(t0)
    add   s4, s4, t1
    addi  s4, s4, 2
    sw    s4, 0(t0)
    addi  s5, s5, 1
    li    t2, 18
    li    t3, 0x00402000
    li    t4, 0x00802000
    bne   s5, t2, 2f
    li    t3, 0x80002800
2:  j     3f
.org 0x4FF8
3:  lw    t6, 0(t4)
    jr    t3
.org 0x5000
    li    t0, 0x00804000
    lw    t1, 0(t0)
    add   s4, s4, t1
    addi  s4, s4, 3
    sw    s4, 0(t0)
    addi  s5, s5, 1
    li    t2, 18
    li    t3, 0x00403000
    li    t4, 0x00801000
    bne   s5, t2, 2f
    li    t3, 0x80002800
2:  j     3f
.org 0x5FF8
3:  lw    t6, 0(t4)
    jr    t3
.org 0x6000
    li    t0, 0x00803000
    lw    t1, 0(t0)
    add   s4, s4, t1
    addi  s4, s4, 4
    sw    s4, 0(t0)
    addi  s5, s5, 1
    li    t2, 18
    li    t3, 0x00404000
    li    t4, 0x00800000
    bne   s5, t2, 2f
    li    t3, 0x80002800
2:  j     3f
.org 0x6FF8
3:  lw    t6, 0(t4)
    jr    t3
.org 0x7000
    li    t0, 0x00802000
    lw    t1, 0(t0)
    add   s4, s4, t1
    addi  s4, s4, 5
    sw    s4, 0(t0)
    addi  s5, s5, 1
    li    t2, 18
    li    t3, 0x00400000
    li    t4, 0x00805000
    bne   s5, t2, 2f
    li    t3, 0x80002800
2:  j     3f
.org 0x7FF8
3:  lw    t6, 0(t4)
    jr    t3
