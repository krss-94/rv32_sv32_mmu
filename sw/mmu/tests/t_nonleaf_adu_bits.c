/* Non-leaf PTE with U, A or D set: reserved for non-leaf PTEs. Privileged spec 1.13 makes it a page fault; Spike d56c7ec implements that. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    W32(DP(0)) = 0x77;
    map_4k(TV(0), DP(0), F_RWAD);
    sfence_all();
    CHECK(probe(0, TV(0)) == 0);
    uint32_t base = *pte_l1(TV(0));
    static const uint32_t bits[] = { PTE_U, PTE_A, PTE_D, PTE_A | PTE_D | PTE_U };
    for (unsigned i = 0; i < 4; i++) {
        *pte_l1(TV(0)) = base | bits[i]; sfence_all();
        CHECK(probe(0, TV(0)) == 13 && pr_val == 0xdead0000u);
        CHECK(probe(1, TV(0)) == 15 && W32(DP(0)) == 0x77);
    }
    *pte_l1(TV(0)) = base; sfence_all();
    CHECK(probe(0, TV(0)) == 0 && pr_val == 0x77);
    T_DONE("t_nonleaf_adu_bits");
}
// SPDX-License-Identifier: Apache-2.0
