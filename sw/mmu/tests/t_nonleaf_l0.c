/* A pointer PTE (V=1, R=W=X=0) at level 0 is invalid: page fault, no walk to a third level. The pointer targets a valid table. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    W32(DP(0)) = 0x77;
    map_4k(TV(0), DP(0), F_RWAD); map_4k(CV, (uint32_t)pg_a, F_RXAD);
    sfence_all();
    CHECK(probe(0, TV(0)) == 0 && probe(2, CV) == 0);
    uint32_t tbl = (*pte_l1(TV(0)) >> 10) << 12, tc = (*pte_l1(CV) >> 10) << 12;
    uint32_t tgt[3] = { tbl, root_pa(), tc };
    for (int i = 0; i < 3; i++) {
        *pte_l0(TV(0)) = PTE_OF(tgt[i], PTE_V); *pte_l0(CV) = PTE_OF(tgt[i], PTE_V); sfence_all();
        CHECK(probe(0, TV(0)) == 13 && pr_val == 0xdead0000u);
        CHECK(probe(1, TV(0)) == 15 && W32(DP(0)) == 0x77);
        CHECK(probe(2, CV) == 12);
    }
    T_DONE("t_nonleaf_l0");
}
// SPDX-License-Identifier: Apache-2.0
