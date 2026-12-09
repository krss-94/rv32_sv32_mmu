/* U-mode with paging on: loads/stores to U pages work and land in the right physical page; an S-only page, a read-only U page and a
 * non-U code page fault with cause/tval/epc of the U access and without effect; S resumes cleanly after each U run. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1); map_ucode();
    map_4k(TV(0), DP(0), PTE_R | PTE_W | PTE_U | PTE_A | PTE_D);   /* U data RW */
    map_4k(TV(1), DP(1), PTE_R | PTE_U | PTE_A | PTE_D);            /* U data RO */
    map_4k(TV(2), DP(2), F_RWAD);                                   /* S-only data */
    map_4k(CV, (uint32_t)pg_a, PTE_R | PTE_X | PTE_U | PTE_A);      /* U code (pg_a: li a0,0xA ; ecall) */
    map_4k(CV + 0x1000, (uint32_t)pg_b, F_RXAD);                    /* S-only code */
    W32(DP(1)) = 0x600du; W32(DP(2)) = 0x5ec0u; W32(DP(0)) = 0; sfence_all();
    for (int i = 0; i < 3; i++) {
        if (i == 2) sfence_all();
        tl_clear(); u_cause = 0;
        run_u(U_ST, TV(0), 0x1234u + (uint32_t)i);
        CHECK(u_cause == 8 && W32(DP(0)) == 0x1234u + (uint32_t)i && tl_nfault == 0);
        CHECK(run_u(U_LD, TV(0), 0) == 0x1234u + (uint32_t)i && u_cause == 8);
        CHECK(run_u(U_LD, TV(1), 0) == 0x600du && u_cause == 8);                         /* RO page readable */
        CHECK(run_u(CV, 0, 0) == 0xA && u_cause == 8 && tl_nfault == 0);                 /* U fetch from a U code page */
        tl_clear();
        CHECK(run_u(U_LD, TV(2), 0) == TV(2));                                           /* rd unchanged: still the address */
        CHECK(u_cause == 13 && u_tval == TV(2) && u_epc == U_LD);
        run_u(U_ST, TV(1), 0xdeadu);
        CHECK(u_cause == 15 && u_tval == TV(1) && u_epc == U_ST && W32(DP(1)) == 0x600du);
        run_u(U_ST, TV(2), 0xdeadu);
        CHECK(u_cause == 15 && u_tval == TV(2) && W32(DP(2)) == 0x5ec0u);
        (void)run_u(CV + 0x1000, 0, 0);
        CHECK(u_cause == 12 && u_tval == CV + 0x1000 && u_epc == CV + 0x1000);
        CHECK(tl_nfault == 4);
        CHECK(W32(TV(2)) == 0x5ec0u && W32(DP(0)) == 0x1234u + (uint32_t)i);                  /* S still reaches its own page (TV(0) is a U page: SUM off) */
    }
    T_DONE("t_u_mode_basic");
}
// SPDX-License-Identifier: Apache-2.0
