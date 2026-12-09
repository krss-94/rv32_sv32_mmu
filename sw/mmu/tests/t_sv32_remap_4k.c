/* 4 KiB mappings: translation, offset preservation, aliasing, remap of a live VA (with sfence.vma va). */
#include "../tl.h"
void s_main(void) {
    tl_setup();
    for (uint32_t i = 0; i < 4; i++) W32(DP(i)) = 0xA000u + i;
    map_4k(TV(0), DP(0), F_RWAD); map_4k(TV(1), DP(1), F_RWAD); map_4k(TV(2), DP(0), F_RWAD);   /* TV(2) aliases TV(0) */
    enable_paging(1);
    CHECK(W32(TV(0)) == 0xA000u && W32(TV(1)) == 0xA001u);
    W32(TV(2)) = 0xBEEFu;                                       /* store via the alias, seen via the other VA and the PA */
    CHECK(W32(TV(0)) == 0xBEEFu && W32(DP(0)) == 0xBEEFu);
    W32(TV(0) + 0x80) = 0x77u; W32(TV(0) + 0xffc) = 0x99u;      /* offsets inside the page are kept */
    CHECK(W32(DP(0) + 0x80) == 0x77u && W32(DP(0) + 0xffc) == 0x99u);
    *pte_l0(TV(0)) = ((DP(2) >> 12) << 10) | F_RWAD | PTE_V;   /* remap TV(0) -> DP(2) */
    sfence_va(TV(0));
    CHECK(W32(TV(0)) == 0xA002u && W32(TV(2)) == 0xBEEFu);     /* TV(2) still the old page */
    map_4k(TV(1), DP(3), F_RWAD); sfence_all();
    CHECK(W32(TV(1)) == 0xA003u);
    CHECK(tl_n == 0);
    T_DONE("t_sv32_remap_4k");
}
// SPDX-License-Identifier: Apache-2.0
