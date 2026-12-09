/* D4: a store hitting a D=0 entry must DROP that entry before the re-walk, even when the re-walk faults.
 * PTE is moved (no sfence) so a retained entry is visible: later loads would still see the old page.
 * RTL-only check (UART build): the privileged spec allows either result, D4 does not. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    W32(DP(0)) = 0x1111; W32(DP(1)) = 0x2222;
    map_4k(TV(0), DP(0), PTE_R | PTE_W | PTE_A);
    sfence_all();
    CHECK(probe(0, TV(0)) == 0 && pr_val == 0x1111);          /* fills DTLB with D=0 */
    RTL_BLOCK(
        *pte_l0(TV(0)) = PTE_OF(DP(1), PTE_R | PTE_A | PTE_V);  /* moved, now read-only; no sfence */
        CHECK(probe(1, TV(0)) == 15);                           /* adf hit -> invalidate -> re-walk faults */
        CHECK(probe(0, TV(0)) == 0 && pr_val == 0x2222);        /* old entry must be gone */
        CHECK(W32(DP(0)) == 0x1111 && W32(DP(1)) == 0x2222);
    );
    sfence_all();
    T_DONE("t_ad_d4_inv_drop");
}
// SPDX-License-Identifier: Apache-2.0
