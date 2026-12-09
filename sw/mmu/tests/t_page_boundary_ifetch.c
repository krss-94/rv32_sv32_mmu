/* Straight-line code crossing a page boundary: the second page is fetched through its OWN translation (not PA+4 of the first page) in every
 * TLB state, and a bad second page (V=0, no X, U) faults precisely at the boundary with the first page's instructions already retired. */
#include "../tl.h"
static uint32_t at_a1;
static uint32_t fix_a1(uint32_t c, uint32_t tv, uint32_t epc) { (void)tv; (void)epc; snap_frame(); at_a1 = SNAP_A(1); return c == 12 ? TL_RA : TL_SKIP; }
void s_main(void) {
    tl_setup(); enable_paging(1);
    uint32_t o1, r;
    map_4k(CV, (uint32_t)pg_a, F_RXAD);
    static const uint32_t second[3] = { 0, 0, 0 };
    (void)second;
    char *pg[3] = { pg_b, pg_c, pg_a };                               /* second page: physically adjacent (B), non-adjacent (C), the first page again (A) */
    uint32_t want[3] = { 0xB, 0xC, 0xA };
    for (int k = 0; k < 3; k++) {
        map_4k(CV + 0x1000, (uint32_t)pg[k], F_RXAD); sfence_all();
        for (int st = 0; st < 4; st++) {                              /* 0 cold, 1 first page warm, 2 second page warm, 3 both warm */
            sfence_all(); tl_clear();
            if (st == 1 || st == 3) (void)callv(CV, 0, 0);
            if (st == 2 || st == 3) (void)callv(CV + 0x1000, 0, 0);
            tl_clear();
            r = callv2(CV + 0xff8, 0, 5, &o1);
            CHECK(r == want[k] && o1 == 8 && tl_nfault == 0);
        }
    }
    tl_fix = fix_a1;
    uint32_t bad_fl[3] = { 0, PTE_R | PTE_A | PTE_D, PTE_R | PTE_X | PTE_U | PTE_A | PTE_D };   /* V=0, no X, U page */
    for (int k = 0; k < 3; k++) {
        if (k == 0) *pte_l0(CV + 0x1000) = 0; else map_4k(CV + 0x1000, (uint32_t)pg_b, bad_fl[k]);
        sfence_all(); tl_clear(); at_a1 = 0;
        r = callv2(CV + 0xff8, 0x44, 5, &o1);
        CHECK(r == 0x44 && tl_nfault == 1 && tl_log[0].cause == 12 && tl_log[0].tval == CV + 0x1000 && tl_log[0].epc == CV + 0x1000);
        CHECK(at_a1 == 8);                                            /* both addi of the first page retired before the fault */
    }
    T_DONE("t_page_boundary_ifetch");
}
// SPDX-License-Identifier: Apache-2.0
