/* B11c step 6: extra directed fusion+MMU tests (idiom 5 = ADD/ADDI + zero-offset LW; pend2 = the LW half draining after the fused issue).
 * F  S-mode LW from a U page, SUM=0 (page fault, ADD still visible) and SUM=1 (ok); ADD/ADDI forms; cold/warm TLB
 * F2 U-mode fused pair (u_page+0x40: add a0,a0,a1 ; lw a0,0(a0)): ok on a U page, load fault on an S-only page (ADD visible, LW not done)
 * G  store adjacent to the pair: sw after the pair ok (cold/warm); sw to a read-only page faults (LW done, SW precise); sw of the ADD result
 * H  loop add a2,a2,a5 ; lw a3,0(a2) with ADD rd == LW base, every iteration faults (unmapped page); and ADD rd == LW rd with a fault
 * I  trap while the pair drains: the instruction right after the pair faults (load 13, store 15); ADD and LW must already be visible
 * Handler temps (t3..t6, s0,s1,s3,s10) are never used. Pool use stays inside DP(0..7). */
#include "../tl.h"
#define U_FLW (UV + 0x40)
static uint32_t at_a2, at_a3, at_a6, map_dp;
static uint32_t fix_snap_map(uint32_t c, uint32_t tv, uint32_t epc) { (void)epc; snap_frame(); at_a2 = SNAP_A(2); at_a3 = SNAP_A(3); at_a6 = SNAP_A(6);
    if (c == 13 || c == 15) { map_4k(tv & ~0xfffu, DP(map_dp), F_RWAD); return TL_RETRY; } return TL_SKIP; }
static uint32_t fix_loop(uint32_t c, uint32_t tv, uint32_t epc) { (void)epc;
    if (c == 13) { map_4k(tv & ~0xfffu, DP(2 + (((tv - TV(12)) >> 12) & 3)), F_RWAD); return TL_RETRY; } return TL_SKIP; }

void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(TV(0), DP(0), F_RWAD); sfence_all();

    /* F: S-mode access to a U page, SUM=0 faults, SUM=1 works */
    map_4k(TV(10), DP(6), PTE_U | F_RWAD); W32(DP(6) + 8) = 0x77; W32(DP(6) + 4) = 0x66; sfence_all();
    for (int i = 0; i < 8; i++) {
        int sum = i & 1, addi = (i >> 1) & 1, cold = (i >> 2) & 1;
        if (cold) sfence_all();
        if (sum) csr_sstatus_set(SSTATUS_SUM); else csr_sstatus_clr(SSTATUS_SUM);
        tl_fix = 0; tl_clear();
        uint32_t want = addi ? TV(10) + 4 : TV(10) + 8, exp = addi ? 0x66 : 0x77;
        register uint32_t a4 __asm__("a4") = TV(10), a5 __asm__("a5") = 8, a2 __asm__("a2"), a3 __asm__("a3") = 0x5e5e5e5e, a6 __asm__("a6");
        if (addi) __asm__ volatile("la a6, 1f\n addi a2, a4, 4\n 1: lw a3, 0(a2)" : "=r"(a2), "+r"(a3), "=r"(a6) : "r"(a4), "r"(a5) : "memory");
        else      __asm__ volatile("la a6, 1f\n add a2, a4, a5\n 1: lw a3, 0(a2)" : "=r"(a2), "+r"(a3), "=r"(a6) : "r"(a4), "r"(a5) : "memory");
        CHECK(a2 == want);
        if (sum) CHECK(a3 == exp && tl_nfault == 0);
        else     CHECK(a3 == 0x5e5e5e5e && tl_nfault == 1 && tl_log[0].cause == 13 && tl_log[0].tval == want && tl_log[0].epc == a6);
    }
    csr_sstatus_clr(SSTATUS_SUM);

    /* F2: U-mode fused pair */
    map_ucode(); map_4k(TV(11), DP(7), PTE_U | F_RWAD); map_4k(TV(20), DP(7), F_RWAD); W32(DP(7) + 4) = 0x99; sfence_all();
    for (int i = 0; i < 4; i++) {
        if (i & 1) sfence_all();
        tl_fix = 0; tl_clear(); u_cause = 0; u_tval = 0; u_epc = 0;
        uint32_t r = run_u(U_FLW, TV(11), 4);
        CHECK(r == 0x99 && u_cause == 8 && tl_nfault == 0);
        tl_clear(); u_cause = 0; u_tval = 0; u_epc = 0;
        r = run_u(U_FLW, TV(20), 4);                                     /* S-only page from U: load page fault, a0 = ADD result (LW did not write) */
        CHECK(r == TV(20) + 4 && u_cause == 13 && u_tval == TV(20) + 4 && u_epc == U_FLW + 4);
    }

    /* G: stores next to the pair */
    map_4k(TV(8), DP(1), F_RWAD); map_4k(TV(9), DP(1), F_RAD); sfence_all();
    for (int i = 0; i < 4; i++) {
        if ((i & 1) == 0) sfence_all();
        tl_fix = 0; tl_clear();
        W32(DP(1) + 8) = 0x1234; W32(DP(1) + 12) = 0; W32(DP(1) + 16) = 0;
        register uint32_t a4 __asm__("a4") = TV(8), a5 __asm__("a5") = 8, a2 __asm__("a2"), a3 __asm__("a3");
        __asm__ volatile("add a2, a4, a5\n lw a3, 0(a2)\n sw a3, 4(a2)\n sw a2, 8(a2)" : "=r"(a2), "=r"(a3) : "r"(a4), "r"(a5) : "memory");
        CHECK(a2 == TV(8) + 8 && a3 == 0x1234 && W32(DP(1) + 12) == 0x1234 && W32(DP(1) + 16) == TV(8) + 8 && tl_n == 0);
    }
    for (int i = 0; i < 4; i++) {
        if (i & 1) sfence_all();
        tl_fix = 0; tl_clear();
        W32(DP(1) + 8) = 0x4321; W32(DP(1) + 12) = 0xAAAA;
        register uint32_t a4 __asm__("a4") = TV(9), a5 __asm__("a5") = 8, a2 __asm__("a2"), a3 __asm__("a3"), a6 __asm__("a6");
        __asm__ volatile("la a6, 1f\n add a2, a4, a5\n lw a3, 0(a2)\n 1: sw a3, 4(a2)" : "=r"(a2), "=r"(a3), "=r"(a6) : "r"(a4), "r"(a5) : "memory");
        CHECK(a2 == TV(9) + 8 && a3 == 0x4321 && W32(DP(1) + 12) == 0xAAAA && tl_nfault == 1 && tl_log[0].cause == 15 && tl_log[0].tval == TV(9) + 12 && tl_log[0].epc == a6);
    }

    /* H: loop, ADD rd == LW base, every iteration faults */
    for (int k = 0; k < 4; k++) W32(DP(2 + k)) = 0x100u + k;
    for (int i = 0; i < 6; i++) *pte_l0(TV(12 + i)) = 0;
    sfence_all(); tl_fix = fix_loop; tl_clear();
    {
        register uint32_t a2 __asm__("a2") = TV(12) - 0x1000, a5 __asm__("a5") = 0x1000, a6 __asm__("a6") = 6, a7 __asm__("a7") = 0, a3 __asm__("a3"), a1 __asm__("a1");
        __asm__ volatile("la a1, 3f\n 1: add a2, a2, a5\n 3: lw a3, 0(a2)\n add a7, a7, a3\n addi a6, a6, -1\n bnez a6, 1b"
                         : "+r"(a2), "+r"(a6), "+r"(a7), "=r"(a3), "=r"(a1) : "r"(a5) : "memory");
        CHECK(a2 == TV(12) + 5 * 0x1000 && a7 == (0x100u + 0x101u + 0x102u + 0x103u + 0x100u + 0x101u) && a6 == 0);
        CHECK(tl_nfault == 6);
        for (int i = 0; i < 6 && i < 24; i++) CHECK(tl_log[i].cause == 13 && tl_log[i].tval == TV(12 + i) && tl_log[i].epc == a1);
    }
    /* H2: ADD rd == LW rd with a fault: the ADD result must be visible at the trap, the retried LW then overwrites it */
    map_dp = 3; tl_fix = fix_snap_map; at_a2 = 0;
    for (int i = 0; i < 4; i++) {
        *pte_l0(TV(24)) = 0; sfence_all(); tl_clear(); W32(DP(3) + 8) = 0x3030 + i;
        register uint32_t b2 __asm__("a2") = TV(24), b5 __asm__("a5") = 8, b6 __asm__("a6");
        __asm__ volatile("la a6, 1f\n add a2, a2, a5\n 1: lw a2, 0(a2)" : "+r"(b2), "=r"(b6) : "r"(b5) : "memory");
        CHECK(at_a2 == TV(24) + 8 && b2 == 0x3030u + i && tl_nfault == 1 && tl_log[0].epc == b6);
    }

    /* I: the instruction right behind the pair faults while the pair drains */
    map_4k(TV(25), DP(5), F_RWAD); W32(DP(5) + 8) = 0xABCD; map_dp = 6; tl_fix = fix_snap_map;
    for (int i = 0; i < 4; i++) {
        *pte_l0(TV(26)) = 0; sfence_all(); tl_clear(); at_a2 = at_a3 = at_a6 = 0; W32(DP(6)) = 0xBEEF;
        register uint32_t a4 __asm__("a4") = TV(25), a5 __asm__("a5") = 8, a7 __asm__("a7") = TV(26), a2 __asm__("a2"), a3 __asm__("a3"), a6 __asm__("a6"), a1 __asm__("a1"), a0 __asm__("a0");
        if (i & 1) __asm__ volatile("la a1, 1f\n add a2, a4, a5\n lw a3, 0(a2)\n 1: sw a3, 0(a7)\n lw a0, 0(a7)" : "=r"(a2), "=r"(a3), "=r"(a1), "=r"(a0) : "r"(a4), "r"(a5), "r"(a7) : "memory");
        else       __asm__ volatile("la a1, 1f\n add a2, a4, a5\n lw a3, 0(a2)\n 1: lw a6, 0(a7)\n add a0, a6, a3" : "=r"(a2), "=r"(a3), "=r"(a1), "=r"(a6), "=r"(a0) : "r"(a4), "r"(a5), "r"(a7) : "memory");
        CHECK(tl_nfault == 1 && tl_log[0].epc == a1 && tl_log[0].tval == TV(26));
        CHECK(at_a2 == TV(25) + 8 && at_a3 == 0xABCD);
        if (i & 1) CHECK(tl_log[0].cause == 15 && a0 == 0xABCD && W32(DP(6)) == 0xABCD);
        else       CHECK(tl_log[0].cause == 13 && a6 == 0xBEEF && a0 == 0xBEEFu + 0xABCDu);
    }
    tl_fix = 0;
    T_DONE("t_fused_mmu2");
}
// SPDX-License-Identifier: Apache-2.0
