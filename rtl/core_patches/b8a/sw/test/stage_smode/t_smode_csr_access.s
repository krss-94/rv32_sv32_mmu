# B8a directed test: csrrs/csrrc with rs1=x0 neither write nor trap on a read-only CSR;
# a real write to a read-only CSR traps as illegal instruction (mcause 2) with no rd write-back;
# live read of a free-running counter is not replaced by a stale forwarded value.
.section .text
.globl _start
_start:
    la    x1, handler
    csrrw x0, mtvec, x1
    nop
    nop
    csrrs x5, 0xC00, x0          # read-only CSR, rs1=x0: legal, no trap (unimplemented -> 0)
    li    x6, 0x11               # sentinel: must execute
    csrrs x10, 0xB04, x0         # live counter read twice back-to-back
    csrrs x11, 0xB04, x0
    li    x9, 0x55
    li    x2, 1
trapper:
    csrrw x9, 0xC00, x2          # write to read-only CSR: illegal, rd (x9) must stay 0x55
    li    x8, 0x22               # younger: must NOT execute
    li    x8, 0x23
    nop
    nop
handler:
    csrrs x20, mcause, x0
    csrrs x21, mepc, x0
    la    x24, trapper
    li    x22, 0x33
loop:
    j loop
