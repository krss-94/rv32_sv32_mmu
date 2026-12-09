/* Changing a PTE without sfence.vma: the RTL keeps using the cached translation (legal; RTL-only checks, Spike flushes). After the fence
 * the new mapping / permission / invalid state is in force (checked on both). */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    W32(DP(0)) = 0x100; W32(DP(1)) = 0x101; W32(DP(4)) = 0x200; W32(DP(2)) = 0x102;
    map_4k(TV(0), DP(0), F_RWAD); map_4k(TV(1), DP(1), F_RWAD); map_4k(TV(2), DP(2), F_RWAD); map_4k(CV, (uint32_t)pg_a, F_RXAD);
    sfence_all();
    CHECK(W32(TV(0)) == 0x100 && W32(TV(1)) == 0x101 && W32(TV(2)) == 0x102 && callv(CV, 0, 0) == 0xA);
    *pte_l0(TV(0)) = PTE_OF(DP(4), F_RWAD | PTE_V);            /* remap */
    *pte_l0(TV(1)) = PTE_OF(DP(1), F_RAD | PTE_V);             /* drop W */
    *pte_l0(TV(2)) = 0;                                         /* invalidate */
    *pte_l0(CV) = PTE_OF(pg_b, F_RXAD | PTE_V);
    CHECK_RTL(W32(TV(0)) == 0x100);
    CHECK_RTL(callv(CV, 0, 0) == 0xA);
    CHECK_RTL(W32(TV(2)) == 0x102);
    RTL_BLOCK( W32(TV(1)) = 0x999; );                           /* stale entry still has W */
    CHECK_RTL(W32(DP(1)) == 0x999);
    sfence_all();
    W32(DP(1)) = 0x101;
    CHECK(W32(TV(0)) == 0x200 && callv(CV, 0, 0) == 0xB);
    CHECK(probe(0, TV(2)) == 13);
    CHECK(probe(0, TV(1)) == 0 && pr_val == 0x101);
    CHECK(probe(1, TV(1)) == 15 && W32(DP(1)) == 0x101);
    T_DONE("t_stale_tlb_without_sfence");
}
// SPDX-License-Identifier: Apache-2.0
