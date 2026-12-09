/* B10a: S-mode trap entry. sscratch holds the handler stack top; sp is swapped with it so the faulting context's sp is untouched. */
    .section .text
    .align 4
    .globl s_trap_entry
s_trap_entry:
    csrrw sp, sscratch, sp
    addi  sp, sp, -64
    sw ra,  0(sp);  sw t0,  4(sp);  sw t1,  8(sp);  sw t2, 12(sp)
    sw a0, 16(sp);  sw a1, 20(sp);  sw a2, 24(sp);  sw a3, 28(sp)
    sw a4, 32(sp);  sw a5, 36(sp);  sw a6, 40(sp);  sw a7, 44(sp)
    sw t3, 48(sp);  sw t4, 52(sp);  sw t5, 56(sp);  sw t6, 60(sp)
    csrr a0, scause
    csrr a1, stval
    csrr a2, sepc
    call s_trap_c                  /* returns the resume PC */
    csrw sepc, a0
    lw ra,  0(sp);  lw t0,  4(sp);  lw t1,  8(sp);  lw t2, 12(sp)
    lw a0, 16(sp);  lw a1, 20(sp);  lw a2, 24(sp);  lw a3, 28(sp)
    lw a4, 32(sp);  lw a5, 36(sp);  lw a6, 40(sp);  lw a7, 44(sp)
    lw t3, 48(sp);  lw t4, 52(sp);  lw t5, 56(sp);  lw t6, 60(sp)
    addi  sp, sp, 64
    csrrw sp, sscratch, sp         /* user sp back, sscratch re-armed */
    sret
// SPDX-License-Identifier: Apache-2.0
