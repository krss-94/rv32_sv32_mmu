/* B10c: one U-mode code page and the S<->U switch (position independent U code, mapped at UVA). */
    .section .pgcode, "ax"
    .option norelax
    .balign 4096
    .globl u_page
u_page:
u_ld:   lw   a0, 0(a0)          /* +0x00: read *a0 */
        ecall
    .balign 16
u_st:   sw   a1, 0(a0)          /* +0x10: write *a0 = a1 */
        ecall
    .balign 4096
/* run_u(uva, a0, a1): sret to U; returns when the handler resumes S at u_ret_pc (U ecall or U fault) */
    .section .text
    .globl run_u, u_ret_pc
run_u:
    addi  sp, sp, -16
    sw    ra, 0(sp)
    la    t0, 1f
    la    t1, u_ret_pc
    sw    t0, 0(t1)
    csrw  sepc, a0
    li    t0, 0x100
    csrc  sstatus, t0              /* SPP = 0 */
    mv    a0, a1
    mv    a1, a2
    sret
1:  lw    ra, 0(sp)
    addi  sp, sp, 16
    ret
    .section .bss
    .balign 4
u_ret_pc: .space 4
// SPDX-License-Identifier: Apache-2.0
