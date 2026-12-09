/* Svade: a store through a leaf with D=0 (or A=0) takes a store page fault (15); loads from D=0 pages are fine; memory and PTE stay unchanged. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); map_ucode(); enable_paging(1);
    W32(DP(0)) = 0xAAAA; W32(DP(1)) = 0xBBBB; W32(DP(2)) = 0xCCCC;
    map_4k(TV(0), DP(0), PTE_R | PTE_W | PTE_A);               /* D=0 */
    map_4k(TV(1), DP(1), PTE_R | PTE_W | PTE_D);               /* A=0 */
    map_4k(TV(2), DP(2), PTE_U | PTE_R | PTE_W | PTE_A);       /* U page, D=0 */
    sfence_all();
    CHECK(probe(0, TV(0)) == 0 && pr_val == 0xAAAA);            /* the load caches an entry with D=0 */
    CHECK(probe(1, TV(0)) == 15 && W32(DP(0)) == 0xAAAA);
    CHECK(*pte_l0(TV(0)) == PTE_OF(DP(0), PTE_R | PTE_W | PTE_A | PTE_V));
    CHECK(probe(1, TV(1)) == 15 && W32(DP(1)) == 0xBBBB);
    CHECK(probe(0, TV(1)) == 13);
    run_u(U_ST, TV(2), 0x1234);
    CHECK(u_cause == 15 && u_tval == TV(2) && W32(DP(2)) == 0xCCCC);
    *pte_l0(TV(0)) |= PTE_D;
    sfence_va(TV(0));
    CHECK(probe(1, TV(0)) == 0 && W32(DP(0)) == (0x5a5a0000u ^ TV(0)));
    *pte_l0(TV(2)) |= PTE_D; sfence_va(TV(2));
    run_u(U_ST, TV(2), 0x1234);
    CHECK(u_cause == 8 && W32(DP(2)) == 0x1234);
    T_DONE("t_ad_fault_store");
}
// SPDX-License-Identifier: Apache-2.0
