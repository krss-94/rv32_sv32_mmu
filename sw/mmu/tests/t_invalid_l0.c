/* V=0 in the level-0 PTE (also with R/W/X/U/A/D and PPN set): page fault for load/store/fetch, S and U. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); map_ucode(); enable_paging(1);
    W32(DP(0)) = 0x77;
    map_4k(TV(0), DP(0), F_RWAD); map_4k(CV, (uint32_t)pg_a, F_RXAD);
    sfence_all();
    CHECK(probe(0, TV(0)) == 0 && probe(2, CV) == 0);
    uint32_t pat[3] = { 0, PTE_OF(DP(0), PTE_R | PTE_W | PTE_X | PTE_U | PTE_A | PTE_D), 0xfffffffeu };
    for (int i = 0; i < 3; i++) {
        *pte_l0(TV(0)) = pat[i]; *pte_l0(CV) = pat[i]; sfence_all();
        CHECK(probe(0, TV(0)) == 13 && pr_val == 0xdead0000u);
        CHECK(probe(1, TV(0)) == 15 && W32(DP(0)) == 0x77);
        CHECK(probe(2, CV) == 12);
        run_u(U_LD, TV(0), 0);
        CHECK(u_cause == 13);
    }
    *pte_l0(TV(0)) = PTE_OF(DP(0), F_RWAD | PTE_V); sfence_va(TV(0));
    CHECK(probe(0, TV(0)) == 0 && pr_val == 0x77);
    T_DONE("t_invalid_l0");
}
// SPDX-License-Identifier: Apache-2.0
