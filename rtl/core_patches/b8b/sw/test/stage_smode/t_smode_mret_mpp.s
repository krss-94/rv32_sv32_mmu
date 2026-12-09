# B8b lockstep test: mret restores priv from MPP; MPIE/MPP/MPRV rules
.section .text
.globl _start
_start:
    la    x1, mh
    csrw  mtvec, x1
    li    x2, 0x21800          # MPRV, MPP=M
    csrw  mstatus, x2
    la    x3, in_m
    csrw  mepc, x3
    mret
    li    x4, 0xBAD
in_m:
    csrr  x10, mstatus         # still M: MPRV kept, MPP=U, MPIE=1
    li    x24, 0x000E19AA
    and   x10, x10, x24
    li    x2, 0x20880          # MPRV, MPP=S, MPIE
    csrw  mstatus, x2
    la    x3, in_s
    csrw  mepc, x3
    mret
    li    x4, 0xBAD
in_s:
    csrr  x11, sstatus
    li    x12, 0x000C0122
    and   x11, x11, x12
    ecall
    li    x4, 0xBAD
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
