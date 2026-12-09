/* A/D on a 4 MiB superpage leaf (Svade). Superpage SV(0) aliases the RAM at 0x80000000. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    uint32_t off = DP(1) - RAM_BASE, coff = (uint32_t)pg_a - RAM_BASE;
    W32(DP(1)) = 0xC0DE;
    map_4m(SV(0), RAM_BASE, PTE_R | PTE_W | PTE_X | PTE_D);     /* A=0 */
    sfence_all();
    CHECK(probe(0, SV(0) + off) == 13);
    CHECK(probe(1, SV(0) + off) == 15 && W32(DP(1)) == 0xC0DE);
    CHECK(probe(2, SV(0) + coff) == 12);
    CHECK(*pte_l1(SV(0)) == PTE_OF(RAM_BASE, PTE_R | PTE_W | PTE_X | PTE_D | PTE_V));
    map_4m(SV(0), RAM_BASE, PTE_R | PTE_W | PTE_X | PTE_A);     /* D=0 */
    sfence_all();
    CHECK(probe(0, SV(0) + off) == 0 && pr_val == 0xC0DE);
    CHECK(probe(1, SV(0) + off) == 15 && W32(DP(1)) == 0xC0DE);
    CHECK(probe(2, SV(0) + coff) == 0 && pr_val == 0xA);
    *pte_l1(SV(0)) |= PTE_D;                                    /* no sfence: re-walk must pick up D */
    CHECK(probe(1, SV(0) + off) == 0 && W32(DP(1)) == (0x5a5a0000u ^ (SV(0) + off)));
    T_DONE("t_ad_super");
}
// SPDX-License-Identifier: Apache-2.0
