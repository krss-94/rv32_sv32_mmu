/* sfence.vma zero,zero: every cached translation goes. RTL-only: without it the stale mapping is still used (legal for hardware). */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    for (int i = 0; i < 2; i++) { W32(DP(i)) = 0x100 + i; W32(DP(4 + i)) = 0x200 + i; map_4k(TV(i), DP(i), F_RWAD); }
    map_4k(CV, (uint32_t)pg_a, F_RXAD);
    sfence_all();
    CHECK(W32(TV(0)) == 0x100 && W32(TV(1)) == 0x101 && callv(CV, 0, 0) == 0xA);
    for (int i = 0; i < 2; i++) *pte_l0(TV(i)) = PTE_OF(DP(4 + i), F_RWAD | PTE_V);
    *pte_l0(CV) = PTE_OF(pg_b, F_RXAD | PTE_V);
    CHECK_RTL(W32(TV(0)) == 0x100 && W32(TV(1)) == 0x101);
    CHECK_RTL(callv(CV, 0, 0) == 0xA);
    sfence_all();
    CHECK(W32(TV(0)) == 0x200 && W32(TV(1)) == 0x201 && callv(CV, 0, 0) == 0xB);
    T_DONE("t_sfence_all");
}
// SPDX-License-Identifier: Apache-2.0
