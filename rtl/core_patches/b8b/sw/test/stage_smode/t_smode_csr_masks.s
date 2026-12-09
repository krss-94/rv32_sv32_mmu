# B8a mask test, lockstep version (B8b): fields Spike implements beyond our scope
# (extra mstatus bits, wider medeleg, mideleg) are masked off before comparison.
.section .text
.globl _start
_start:
    li    x1, -1
    csrrw x0, mstatus, x1
    nop
    nop
    csrrs x2, mstatus, x0        # x2 = mstatus after all-ones write
    li    x31, 0x000e19aa
    and   x2, x2, x31
    li    x3, 0x00021888         # MIE|MPIE|MPP=11|MPRV
    csrrw x0, mstatus, x0
    nop
    nop
    csrrw x0, mstatus, x3
    nop
    nop
    csrrs x4, sstatus, x0        # M-only bits invisible in sstatus -> 0
    li    x31, 0x000e19aa
    and   x4, x4, x31
    csrrw x0, sstatus, x1        # all-ones through the S view
    nop
    nop
    csrrs x5, mstatus, x0        # M bits preserved + S bits set
    li    x31, 0x000e19aa
    and   x5, x5, x31
    csrrs x6, sstatus, x0        # S view
    li    x31, 0x000c0122
    and   x6, x6, x31
    csrrc x0, sstatus, x1        # clear all S bits through the view
    nop
    nop
    csrrs x7, mstatus, x0        # M bits must remain
    li    x31, 0x000e19aa
    and   x7, x7, x31
    li    x8, 0x00001000         # MPP=2 (reserved)
    csrrw x0, mstatus, x0
    nop
    nop
    csrrw x0, mstatus, x8
    nop
    nop
    csrrs x9, mstatus, x0        # legalised to 0
    li    x31, 0x000e19aa
    and   x9, x9, x31
    csrrw x0, stvec, x1
    nop
    nop
    csrrs x10, stvec, x0         # bit1 cleared
    csrrw x0, sepc, x1
    nop
    nop
    csrrs x11, sepc, x0          # bit0 cleared
    li    x12, 0xA5A55A5A
    csrrw x0, sscratch, x12
    nop
    nop
    csrrs x13, sscratch, x0
    li    x14, 0x8000000D
    csrrw x0, scause, x14
    nop
    nop
    csrrs x15, scause, x0
    li    x16, 0xDEADBEEF
    csrrw x0, stval, x16
    nop
    nop
    csrrs x17, stval, x0
    li    x18, 0x80012345
    csrrw x0, satp, x18
    nop
    nop
    csrrs x19, satp, x0
    csrrw x0, medeleg, x1
    nop
    nop
    csrrs x20, medeleg, x0       # 0xB304: causes 2,8,9,12,13,15; bit 11 = 0
    li    x31, 0x0000b304
    and   x20, x20, x31
    csrrw x0, mideleg, x1
    nop
    nop
    csrrs x21, mideleg, x0       # read-only 0
    li    x31, 0x00000000
    and   x21, x21, x31
    csrrw x22, sscratch, x0      # back-to-back write then read (forwarding path)
    csrrs x23, sscratch, x0
    li    x31, 0x600D
loop:
    j loop
