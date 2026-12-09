# B9c test: sfence.vma with VA flushes only that page; the other cached pages stay stale until sfence.vma x0,x0
# SELFCHECK
# EXPECT x10=0x1000 x11=0x1001 x12=0x1002 x13=0x2000 x14=0x1001 x15=0x1002 x16=0x2001 x18=0x2002
.section .text
.globl _start
_start:
    la    t0, mh
    csrw  mtvec, t0
    li    t0, 0x200000CF
    li    t1, 0x80011800
    sw    t0, 0(t1)
    li    t0, 0x20004801
    li    t1, 0x80011004
    sw    t0, 0(t1)
    li    t0, 0x20004C01
    li    t1, 0x80011008
    sw    t0, 0(t1)
    li    t0, 0x200080CF
    li    t1, 0x80013000
    sw    t0, 0(t1)
    li    t0, 0x200084CF
    li    t1, 0x80013004
    sw    t0, 0(t1)
    li    t0, 0x200088CF
    li    t1, 0x80013008
    sw    t0, 0(t1)
    li    t0, 0x00001000
    li    t1, 0x80020000
    sw    t0, 0(t1)
    li    t0, 0x00001001
    li    t1, 0x80021000
    sw    t0, 0(t1)
    li    t0, 0x00001002
    li    t1, 0x80022000
    sw    t0, 0(t1)
    li    t0, 0x00002000
    li    t1, 0x80023000
    sw    t0, 0(t1)
    li    t0, 0x00002001
    li    t1, 0x80024000
    sw    t0, 0(t1)
    li    t0, 0x00002002
    li    t1, 0x80025000
    sw    t0, 0(t1)
    li    t0, 0x80480011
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
    li    s2, 0x00800000
    lw    x10, 0(s2)
    li    s2, 0x00801000
    lw    x11, 0(s2)
    li    s2, 0x00802000
    lw    x12, 0(s2)
    addi  x17, x0, 1
    ecall
    addi  x17, x0, 0
    li    s4, 0x00800000
    sfence.vma s4, x0
    li    s2, 0x00800000
    lw    x13, 0(s2)
    li    s2, 0x00801000
    lw    x14, 0(s2)
    li    s2, 0x00802000
    lw    x15, 0(s2)
    sfence.vma
    li    s2, 0x00801000
    lw    x16, 0(s2)
    li    s2, 0x00802000
    lw    x18, 0(s2)
    ecall
.org 0x2400
.align 2
mh:
    csrr  t5, mcause
    li    t6, 9
    bne   t5, t6, fin
    beqz  x17, fin
    li    t6, 1
    beq   x17, t6, svc1
    j     fin
svc1:
    li    t3, 0x80013000
    li    t4, 0x20008CCF
    sw    t4, 0(t3)
    li    t3, 0x80013004
    li    t4, 0x200090CF
    sw    t4, 0(t3)
    li    t3, 0x80013008
    li    t4, 0x200094CF
    sw    t4, 0(t3)
    csrr  t5, mepc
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
    li    x31, 0x600D
done:
    j     done
