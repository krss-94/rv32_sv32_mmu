.section .text.init
.globl _start
_start:
  la t0, mtrap
  csrw mtvec, t0
  la t1, pt_root
  li t2, 0x200000CF          # PPN 0x80000 <<10 | D A X W R V  (identity superpage 0x80000000)
  li t0, 2048
  add t0, t0, t1
  sw t2, 0(t0)
  li t2, 0x20100007          # PPN 0x80400 <<10 | W R V   (A=0, D=0) maps VA 0x40000000
  sw t2, 1024(t1)
  srli t1, t1, 12
  li t2, 0x80000000
  or t1, t1, t2
  csrw satp, t1
  sfence.vma
  li t0, 0x1800
  csrc mstatus, t0
  li t0, 0x0800
  csrs mstatus, t0
  la t0, s_entry
  csrw mepc, t0
  mret
s_entry:
  li t3, 0x40000000
  lw t4, 0(t3)
  li t5, 0xFFFF
  j done
mtrap:
  csrr t5, mcause
done:
  la t6, result
  sw t5, 0(t6)
  la a0, pt_root
  lw a1, 1024(a0)
  sw a1, 4(t6)
  la t6, tohost
  li a2, 1
  sw a2, 0(t6)
1: j 1b
.section .data
.balign 4096
pt_root: .space 4096
.balign 8
.globl tohost
tohost: .dword 0
.globl fromhost
fromhost: .dword 0
result: .space 8
