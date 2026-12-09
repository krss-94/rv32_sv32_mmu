# B8a access test, lockstep version (B8b): uses mhartid (0xF14) as the read-only CSR;
# the HPM-counter checks are RTL-only and stay in the original standalone test.
.section .text
.globl _start
_start:
    la    x1, handler
    csrrw x0, mtvec, x1
    nop
    nop
    csrrs x5, 0xF14, x0          # read-only CSR, rs1=x0: legal, no trap (unimplemented -> 0)
    li    x6, 0x11               # sentinel: must execute
    csrrs x10, 0xF14, x0         # read-only CSR read twice back-to-back
    csrrs x11, 0xF14, x0
    li    x9, 0x55
    li    x2, 1
trapper:
    csrrw x9, 0xF14, x2          # write to read-only CSR: illegal, rd (x9) must stay 0x55
    li    x8, 0x22               # younger: must NOT execute
    li    x8, 0x23
    nop
    nop
handler:
    csrrs x20, mcause, x0
    csrrs x21, mepc, x0
    la    x24, trapper
    li    x22, 0x33
    li    x31, 0x600D
loop:
    j loop
