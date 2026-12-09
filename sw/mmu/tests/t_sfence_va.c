/* sfence.vma va,zero: only the page of va (any address inside it) is refreshed; the other page stays stale (RTL-only check). */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    for (int i = 0; i < 2; i++) { W32(DP(i)) = 0x100 + i; W32(DP(4 + i)) = 0x200 + i; W32(DP(2 + 0 * i)) = 0x300; map_4k(TV(i), DP(i), F_RWAD); }
    map_4k(CV, (uint32_t)pg_a, F_RXAD); map_4k(CV + 0x1000, (uint32_t)pg_b, F_RXAD);
    sfence_all();
    CHECK(W32(TV(0)) == 0x100 && W32(TV(1)) == 0x101 && callv(CV, 0, 0) == 0xA);
    for (int i = 0; i < 2; i++) *pte_l0(TV(i)) = PTE_OF(DP(4 + i), F_RWAD | PTE_V);
    sfence_va(TV(0));
    CHECK(W32(TV(0)) == 0x200);
    CHECK_RTL(W32(TV(1)) == 0x101);                            /* other page untouched */
    sfence_va(TV(1) + 0x7fc);                                  /* any address inside the page selects it */
    CHECK(W32(TV(1)) == 0x201);
    CHECK(callv(CV + 0x1000, 0, 0) == 0xB);                    /* fetch side: warm both code pages, remap one, fence by va */
    *pte_l0(CV) = PTE_OF(pg_c, F_RXAD | PTE_V); *pte_l0(CV + 0x1000) = PTE_OF(pg_a, F_RXAD | PTE_V);
    sfence_va(CV);
    CHECK(callv(CV, 0, 0) == 0xC);
    CHECK_RTL(callv(CV + 0x1000, 0, 0) == 0xB);
    sfence_va(CV + 0x1000);
    CHECK(callv(CV + 0x1000, 0, 0) == 0xA);
    T_DONE("t_sfence_va");
}
// SPDX-License-Identifier: Apache-2.0
