/* B11b: trimmed copy of ../u_stubs.S for the random build: u_page (U-mode stubs), pg_a, pg_b, pg_c (contiguous code pages, the
 * fetch targets) and the run_u/callv helpers. The pg_d, pg_s and pg_m pages of the directed tests are left out to save 20 KiB of
 * the 128 KiB RAM for generated code. Layout of every pg_x page: +0 li a0,ID ; +4 ecall ; +8 ret ; ... +0xFF8 addi a1,a1,1 ; +0xFFC addi a1,a1,2. */
    .section .pgcode, "ax"
    .option norelax
    .balign 4096
    .globl u_page
u_page:
u_nop:  ecall                   /* +0x00 */
    .balign 16
u_ld:   lw   a0, 0(a0)          /* +0x10: a0 = *a0 */
        ecall
    .balign 16
u_st:   sw   a1, 0(a0)          /* +0x20: *a0 = a1 */
        ecall
    .balign 16
u_jr:   jr   a0                 /* +0x30: jump to a0 (fetch from another VA in U mode) */
    .balign 4096
    .macro CODEPG name, id
    .globl \name
\name:
    li   a0, \id
    ecall
    ret
    .org  \name + 0xff8
    addi a1, a1, 1
    addi a1, a1, 2
    .endm
    CODEPG pg_a, 0xA
    CODEPG pg_b, 0xB
    CODEPG pg_c, 0xC
    .balign 4096
    .section .text
    .globl run_u, callv, u_ret_pc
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
callv:
    mv    t0, a0
    mv    a0, a1
    mv    a1, a2
    jr    t0
    .section .bss
    .balign 4
u_ret_pc: .space 4
// SPDX-License-Identifier: Apache-2.0
