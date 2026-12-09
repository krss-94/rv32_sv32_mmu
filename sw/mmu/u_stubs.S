/* B10b: page-aligned code pages (section .pgcode) used as execution targets and as the U-mode code page.
 * Physical address == link address (identity). Tests map them at other VAs. All code is position independent.
 * Layout of every pg_x page:  +0x00 li a0,ID ; +0x04 ecall ; +0x08 ret ; ... +0xFF8 addi a1,a1,1 ; +0xFFC addi a1,a1,2
 * (ecall: in S it is cause 9 and the test handler skips it; in U it is cause 8 and ends the U run.)  */
    .section .pgcode, "ax"
    .option norelax
    .balign 4096
    .globl u_page
u_page:                         /* U-mode stubs, each ends in ecall so the S handler can resume the caller */
u_nop:  ecall                   /* +0x00 */
    .balign 16
u_ld:   lw   a0, 0(a0)          /* +0x10: a0 = *a0 */
        ecall
    .balign 16
u_st:   sw   a1, 0(a0)          /* +0x20: *a0 = a1 */
        ecall
    .balign 16
u_jr:   jr   a0                 /* +0x30: jump to a0 (fetch from another VA in U mode) */
    .balign 16
u_flw:  add  a0, a0, a1        /* +0x40 (B11c): fused idiom-5 pair in U mode: a0 = *(a0 + a1), rd of ADD == rd of LW */
        lw   a0, 0(a0)
        ecall
    .balign 16
u_flw2: add  a2, a0, a1         /* +0x50 (B11c): ADD rd != LW rd, base = ADD rd */
        lw   a3, 0(a2)
        ecall
    .balign 16
u_flw3: add  a0, a0, a1         /* +0x60: ADD rd == LW base, LW rd = a2 */
        lw   a2, 0(a0)
        ecall
    .balign 16
u_flw4: add  a2, a0, a1         /* +0x70: ADD rd == LW rd == a2 */
        lw   a2, 0(a2)
        ecall
    .balign 16
u_flw5: addi a0, a0, 4          /* +0x80: ADDI form, rd == LW rd == a0 */
        lw   a0, 0(a0)
        ecall
    .balign 16
u_flw6: nop                     /* +0x90: same pair as +0x40 but 3 nops first (not the first instruction after sret) */
        nop
        nop
        add  a0, a0, a1
        lw   a0, 0(a0)
        ecall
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
    .globl pg_d                 /* branch-shadow page: the last word is a jump back to +0; the page after it is left unmapped */
pg_d:
    li   a0, 0xD
    ecall
    ret
    .org pg_d + 0xff8
    addi a1, a1, 1
    j    pg_d
    .balign 4096
    .globl pg_s0, pg_s1         /* satp-switch pages: the instruction after the csrw must come from the NEW mapping */
pg_s0:
    csrw satp, a1
    li   a0, 0x10
    ret
    .balign 4096
pg_s1:
    csrw satp, a1
    li   a0, 0x20
    ret
    .balign 4096
    .globl pg_m0, pg_m1         /* mul/div chain split across a page boundary (ITLB miss while the divider is busy) */
pg_m0:
    .org pg_m0 + 0xfb8
    lui  a7, 0x10010            /* MDATA_VA = 0x10010000 */
    li   a2, 12345
    li   a3, 67
    li   a6, 89
    li   a0, 0
    mul  a4, a2, a3             /* 827115 */
    divu a5, a4, a6
    add  a0, a0, a5
    remu a5, a4, a6
    add  a0, a0, a5
    div  a5, a4, a3
    add  a0, a0, a5
    mul  a5, a5, a6
    add  a0, a0, a5
    rem  a5, a4, a2
    add  a0, a0, a5
    divu a5, a4, a6             /* last word of the page: the divider is busy while the next page is fetched */
    .balign 4096
pg_m1:
    add  a0, a0, a5
    lw   a5, 0(a7)              /* data walk right behind the divide */
    add  a0, a0, a5
    remu a5, a4, a3
    add  a0, a0, a5
    mul  a5, a2, a3
    add  a0, a0, a5
    ret
    .balign 4096
/* run_u(uva, a0, a1): sret to U at uva with a0/a1; the U ecall/fault ends the run (tl_trap returns u_ret_pc with SPP=1) */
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
callv:                              /* callv(va, a0, a1): tail-jump so a ret in the target returns to callv's caller */
    mv    t0, a0
    mv    a0, a1
    mv    a1, a2
    jr    t0
    .section .bss
    .balign 4
u_ret_pc: .space 4
// SPDX-License-Identifier: Apache-2.0
