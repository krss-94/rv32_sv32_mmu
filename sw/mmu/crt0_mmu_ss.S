/* crt0_mmu_ss.S: copy of crt0_mmu.S for cores WITHOUT mscratch (RTL gap, see B10b finding 2): the M service swaps sp with sscratch (= S trap stack top while S runs normal code) and runs on the S trap stack. Do not request an M service from inside the S trap handler. */
/* B10a: M-mode boot -> S-mode. Paging stays off until the test enables it. */
    .section .text.init
    .globl _start
_start:
    /* Deterministic register state: Spike's boot ROM leaves a0=hartid, a1=DTB pointer (0x1020), t0 etc.; the RTL resets to 0.
     * Zero everything but sp so the two final states can be diffed. */
    .irp r,1,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
    li    x\r, 0
    .endr
    la    sp, __stack_top
    la    t0, m_trap
    csrw  mtvec, t0
    /* delegate to S: ecall-from-U (8), ecall-from-S (9), instr/load/store page fault (12, 13, 15) */
    li    t0, (1<<8)|(1<<9)|(1<<12)|(1<<13)|(1<<15)
    csrw  medeleg, t0
    /* MPP = S */
    li    t0, 0x1800
    csrc  mstatus, t0
    li    t0, 0x0800
    csrs  mstatus, t0
    /* S trap vector and the S trap stack (swapped with sp by s_trap_entry) */
    la    t0, s_trap_entry
    csrw  stvec, t0
    la    t0, __s_trap_stack_top
    csrw  sscratch, t0
    /* clear .bss (includes the page tables); explicit word loop, no libc */
    la    t0, __bss_start
    la    t1, __bss_end
1:  bgeu  t0, t1, 2f
    sw    zero, 0(t0)
    addi  t0, t0, 4
    j     1b
2:  la    t0, s_main
    csrw  mepc, t0
    mret                       /* to S-mode at s_main, paging off */

    .align 2
/* B10b: M-mode trap entry. Two jobs: (1) the "M service" (S executes `mret`, which is illegal in S: cause 2, mepc = that mret;
 * a0..a3 = op/args, results back in a0 (value), a1 (cause or -1), a2 (tval)): used for MPRV tests, see m_svc.c;
 * (2) everything else is fatal as before. sscratch holds the M stack top while in S/U and 0 while in M (Linux-style swap),
 * so a nested M trap (a faulting MPRV access inside the service window) is recognised by sp==0 after the swap. */
m_trap:
    csrrw sp, sscratch, sp
    bnez  sp, 1f
    csrrw sp, sscratch, sp          /* nested M trap: sp is the M sp again, sscratch back to 0 */
    j     m_nested
1:  addi  sp, sp, -80
    sw ra,  0(sp);  sw t0,  4(sp);  sw t1,  8(sp);  sw t2, 12(sp)
    sw a0, 16(sp);  sw a1, 20(sp);  sw a2, 24(sp);  sw a3, 28(sp)
    sw a4, 32(sp);  sw a5, 36(sp);  sw a6, 40(sp);  sw a7, 44(sp)
    sw t3, 48(sp);  sw t4, 52(sp);  sw t5, 56(sp);  sw t6, 60(sp)
    csrr  t0, sscratch              /* the S sp */
    sw    t0, 64(sp)
    csrw  sscratch, zero
    csrr  t0, mcause
    li    t1, 2
    bne   t0, t1, m_unexpected
    csrr  t0, mepc
    sw    t0, 68(sp)                /* a faulting MPRV access (nested M trap) overwrites mepc: keep the S mepc here */
    lw    t1, 0(t0)                 /* M, bare: physical read of the trapping instruction */
    li    t2, 0x30200073            /* mret */
    bne   t1, t2, m_unexpected
    call  m_svc_c                   /* a0..a3 still hold the caller's arguments */
    sw    a0, 16(sp)
    la    t0, m_res_cause
    lw    t1, 0(t0)
    sw    t1, 20(sp)
    la    t0, m_res_tval
    lw    t1, 0(t0)
    sw    t1, 24(sp)
    lw    t0, 68(sp)
    addi  t0, t0, 4
    csrw  mepc, t0
    li    t0, 0x1800                /* MPP = S (a nested trap in the service window leaves MPP = U) */
    csrc  mstatus, t0
    li    t0, 0x0800
    csrs  mstatus, t0
    lw    t0, 64(sp)
    csrw  sscratch, t0              /* temp: the S sp */
    lw ra,  0(sp);  lw t0,  4(sp);  lw t1,  8(sp);  lw t2, 12(sp)
    lw a0, 16(sp);  lw a1, 20(sp);  lw a2, 24(sp);  lw a3, 28(sp)
    lw a4, 32(sp);  lw a5, 36(sp);  lw a6, 40(sp);  lw a7, 44(sp)
    lw t3, 48(sp);  lw t4, 52(sp);  lw t5, 56(sp);  lw t6, 60(sp)
    addi  sp, sp, 80                /* sp = M stack top */
    csrrw sp, sscratch, sp          /* sp = S sp, sscratch = M stack top again */
    mret
m_nested:                           /* only legal inside the service window (m_in_svc); the access is skipped */
    addi  sp, sp, -16
    sw    t0, 0(sp)
    sw    t1, 4(sp)
    la    t0, m_in_svc
    lw    t0, 0(t0)
    beqz  t0, m_unexpected
    csrr  t0, mcause
    la    t1, m_res_cause
    sw    t0, 0(t1)
    csrr  t0, mtval
    la    t1, m_res_tval
    sw    t0, 0(t1)
    csrr  t0, mepc
    addi  t0, t0, 4
    csrw  mepc, t0
    lw    t0, 0(sp)
    lw    t1, 4(sp)
    addi  sp, sp, 16
    mret                            /* back to M (MPP = M after the trap) */
m_unexpected:                       /* unexpected M-mode trap: report and stop */
    csrr  a0, mcause
    csrr  a1, mepc
    csrr  a2, mtval
    la    sp, __stack_top
    call  m_fatal
3:  j     3b
// SPDX-License-Identifier: Apache-2.0
