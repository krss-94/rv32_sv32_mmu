/* B11c: fusion idioms 3 (AUIPC+JALR) and 5 (ADD/ADDI + zero-offset LW) together with the MMU. Registers are fixed so that each pair is adjacent:
 * a4,a5 inputs; a2 = ADD/AUIPC result; a3 = LW result / JALR link; a6 = pc label; a7 = dependent consumer. The handler temps (t3..t6, s0,s1,s3,s10) are not used.
 * Sections: A LW page fault (cold/warm TLB, ADD and ADDI forms, precise: the ADD result must be visible after the fault); B walk stall + dependent use,
 * LW rd == ADD rd; C idiom 3 link/base values (rd differs, rd == x0, rd equal); D sfence / satp write right after a fused pair;
 * E fused-looking pair across a page boundary (second page mapped / unmapped: fetch fault on the second instruction, first retired). */
#include "../tl.h"
extern char fz_a[], fz_b[];
__asm__(".pushsection .pgcode, \"ax\"\n .option push\n .option norelax\n .balign 4096\n .globl fz_a\n fz_a:\n .space 0xff8\n addi a1, a1, 1\n add a2, a0, a1\n"
        " .globl fz_b\n fz_b:\n lw a3, 0(a2)\n addi a0, a3, 0\n ret\n .space 0xff4\n .option pop\n .popsection");
static uint32_t next_dp;
static uint32_t fix_map(uint32_t c, uint32_t tv, uint32_t epc) { (void)epc; if (c == 13) { map_4k(tv & ~0xfffu, DP(next_dp), F_RWAD); return TL_RETRY; } return TL_SKIP; }
static uint32_t at_a2, at_a1;
static uint32_t fix_snap(uint32_t c, uint32_t tv, uint32_t epc) { (void)tv; (void)epc; snap_frame(); at_a2 = SNAP_A(2); at_a1 = SNAP_A(1); return c == 12 ? TL_RA : TL_SKIP; }

void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(TV(0), DP(0), F_RWAD); sfence_all();                       /* gives TV(*) an L0 table */
    /* A: fused LW takes a load page fault, handler maps the page, retry */
    tl_fix = fix_map; next_dp = 2;
    for (int i = 0; i < 8; i++) {
        uint32_t va = TV(5), off = 4u * (i & 1), exp = 0x1000u + i;
        *pte_l0(va) = 0; sfence_all(); if (i & 2) { sfence_va(va); }
        uint32_t want_addr = va + off;
        if (i & 4) { want_addr = va + 4; exp += 0x100; W32(DP(2) + 4) = exp; } else W32(DP(2) + off) = exp;
        tl_clear();
        register uint32_t a4 __asm__("a4") = va, a5 __asm__("a5") = off, a2 __asm__("a2"), a3 __asm__("a3"), a6 __asm__("a6");
        if (i & 4) __asm__ volatile("la a6, 1f\n addi a2, a4, 4\n 1: lw a3, 0(a2)" : "=r"(a2), "=r"(a3), "=r"(a6) : "r"(a4), "r"(a5) : "memory");
        else       __asm__ volatile("la a6, 1f\n add a2, a4, a5\n 1: lw a3, 0(a2)" : "=r"(a2), "=r"(a3), "=r"(a6) : "r"(a4), "r"(a5) : "memory");
        CHECK(a2 == want_addr && a3 == exp && tl_nfault == 1 && tl_log[0].cause == 13 && tl_log[0].tval == want_addr && tl_log[0].epc == a6);
    }
    /* B: cold TLB (walk stall) with an immediately dependent consumer; LW rd == ADD rd */
    tl_fix = 0;
    map_4k(TV(6), DP(3), F_RWAD); W32(DP(3)) = 0x40; W32(DP(3) + 8) = 0x2222; sfence_all();
    for (int i = 0; i < 6; i++) {
        if (i % 2 == 0) sfence_all();
        register uint32_t a4 __asm__("a4") = TV(6), a5 __asm__("a5") = 8, a2 __asm__("a2"), a3 __asm__("a3"), a7 __asm__("a7");
        __asm__ volatile("add a2, a4, a5\n lw a3, 0(a2)\n add a7, a2, a3" : "=r"(a2), "=r"(a3), "=r"(a7) : "r"(a4), "r"(a5) : "memory");
        CHECK(a2 == TV(6) + 8 && a3 == 0x2222 && a7 == TV(6) + 8 + 0x2222);
        register uint32_t b2 __asm__("a2") = TV(6), b5 __asm__("a5") = 8;
        __asm__ volatile("add a2, a2, a5\n lw a2, 0(a2)" : "+r"(b2) : "r"(b5) : "memory");   /* same rd: final a2 must be the loaded word */
        CHECK(b2 == 0x2222);
    }
    /* C: idiom 3 */
    for (int i = 0; i < 6; i++) {
        register uint32_t a2 __asm__("a2"), a3 __asm__("a3"), a6 __asm__("a6");
        __asm__ volatile("la a6, 1f\n 1: auipc a2, 0\n jalr a3, 12(a2)\n nop\n nop" : "=r"(a2), "=r"(a3), "=r"(a6) :: "memory");
        CHECK(a2 == a6 && a3 == a6 + 8);                              /* base = pc of the AUIPC, link = pc of the JALR + 4 */
        register uint32_t b2 __asm__("a2"), b6 __asm__("a6");
        __asm__ volatile("la a6, 1f\n 1: auipc a2, 0\n jalr zero, 12(a2)\n nop\n nop" : "=r"(b2), "=r"(b6) :: "memory");
        CHECK(b2 == b6);
        register uint32_t c2 __asm__("a2"), c6 __asm__("a6");
        __asm__ volatile("la a6, 1f\n 1: auipc a2, 0\n jalr a2, 12(a2)\n nop\n nop" : "=r"(c2), "=r"(c6) :: "memory");
        CHECK(c2 == c6 + 8);                                          /* rd equal: link wins, never the dead AUIPC value */
    }
    /* D: sfence / satp write right after a fused pair (pend2 still draining) */
    for (int i = 0; i < 6; i++) {
        uint32_t satp = csr_satp_r();
        register uint32_t a4 __asm__("a4") = TV(6), a5 __asm__("a5") = 8, a2 __asm__("a2"), a3 __asm__("a3"), a7 __asm__("a7"), a1 __asm__("a1") = satp;
        if (i % 2 == 0) __asm__ volatile("add a2, a4, a5\n lw a3, 0(a2)\n sfence.vma zero, zero\n add a7, a2, a3" : "=r"(a2), "=r"(a3), "=r"(a7) : "r"(a4), "r"(a5) : "memory");
        else            __asm__ volatile("add a2, a4, a5\n lw a3, 0(a2)\n csrw satp, a1\n add a7, a2, a3" : "=r"(a2), "=r"(a3), "=r"(a7) : "r"(a4), "r"(a5), "r"(a1) : "memory");
        CHECK(a2 == TV(6) + 8 && a3 == 0x2222 && a7 == TV(6) + 8 + 0x2222);
    }
    /* E: pair across a page boundary (static pages fz_a/fz_b below; the core fetches from a separate memory, so code cannot be written at run time).
     * fz_a +0xff8 addi a1,a1,1 ; +0xffc add a2,a0,a1 | fz_b +0 lw a3,0(a2) ; +4 addi a0,a3,0 ; +8 ret */
    map_4k(TV(7), DP(4), F_RWAD); W32(DP(4) + 4) = 0xCAFE; sfence_all();
    map_4k(CV, (uint32_t)fz_a, F_RXAD); map_4k(CV + 0x1000, (uint32_t)fz_b, F_RXAD); sfence_all();
    for (int st = 0; st < 4; st++) {
        uint32_t o1 = 0;
        if (st & 1) callv2(CV + 0xff8, TV(7), 3, &o1);                  /* warm: ITLB (both code pages) and DTLB hold the entries, no walk during the pair */
        else sfence_all();                                              /* cold: both ITLB walks and the DTLB walk happen around the pair */
        tl_clear(); o1 = 0;
        uint32_t r = callv2(CV + 0xff8, TV(7), 3, &o1);                 /* a1 = 3+1 -> addr TV(7)+4 */
        CHECK(r == 0xCAFE && o1 == 4 && tl_nfault == 0);
    }
    *pte_l0(CV + 0x1000) = 0; sfence_all(); tl_fix = fix_snap; at_a2 = at_a1 = 0; tl_clear();
    { uint32_t o1 = 0; uint32_t r = callv2(CV + 0xff8, TV(7), 3, &o1);
      CHECK(r == TV(7) && tl_nfault == 1 && tl_log[0].cause == 12 && tl_log[0].tval == CV + 0x1000 && tl_log[0].epc == CV + 0x1000);
      CHECK(at_a2 == TV(7) + 4 && at_a1 == 4); }                        /* the ADD (first of the pair) retired before the fetch fault */
    T_DONE("t_fused_mmu");
}
// SPDX-License-Identifier: Apache-2.0
