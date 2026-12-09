/* V=0 in the level-1 PTE (including V=0 with every other bit set): page fault for load/store/fetch, from S and U. */
#include "../tl.h"
static void all_fault(int cs) {
    CHECK(probe(0, TV(0)) == 13 && pr_val == 0xdead0000u);
    CHECK(probe(1, TV(0)) == 15 && W32(DP(0)) == 0x77);
    CHECK(probe(2, CV) == 12);
    (void)cs;
}
void s_main(void) {
    tl_setup(); map_ucode(); enable_paging(1);
    W32(DP(0)) = 0x77;
    map_4k(TV(0), DP(0), F_RWAD); map_4k(CV, (uint32_t)pg_a, F_RXAD);
    sfence_all();
    CHECK(probe(0, TV(0)) == 0 && probe(2, CV) == 0 && pr_val == 0xA);
    uint32_t st = *pte_l1(TV(0)), sc = *pte_l1(CV);
    *pte_l1(TV(0)) = st & ~PTE_V; *pte_l1(CV) = sc & ~PTE_V; sfence_all();
    all_fault(0);
    *pte_l1(TV(0)) = 0xfffffffeu; *pte_l1(CV) = 0xfffffffeu; sfence_all();
    all_fault(1);
    map_4k(UV + 0x400000u * 0, (uint32_t)u_page, PTE_U | PTE_R | PTE_X | PTE_A);   /* UV window is valid: sanity */
    run_u(U_LD, TV(0), 0);
    CHECK(u_cause == 13 && u_tval == TV(0));
    run_u(U_ST, TV(0), 5);
    CHECK(u_cause == 15 && W32(DP(0)) == 0x77);
    *pte_l1(TV(0)) = st; *pte_l1(CV) = sc; sfence_all();
    CHECK(probe(0, TV(0)) == 0 && pr_val == 0x77 && probe(2, CV) == 0);
    T_DONE("t_invalid_l1");
}
// SPDX-License-Identifier: Apache-2.0
