/* Reserved encoding W=1,R=0 (with and without X, U, A, D) at level 0 and on a superpage: page fault for every access type. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    uint32_t off = DP(1) - RAM_BASE, coff = (uint32_t)pg_a - RAM_BASE;
    W32(DP(0)) = 0x77; W32(DP(1)) = 0x88;
    static const uint32_t fl[] = { PTE_W, PTE_W | PTE_A | PTE_D, PTE_W | PTE_X, PTE_W | PTE_X | PTE_A | PTE_D,
                                   PTE_W | PTE_U | PTE_A | PTE_D, PTE_W | PTE_X | PTE_U | PTE_A | PTE_D };
    for (unsigned i = 0; i < sizeof fl / sizeof fl[0]; i++) {
        map_4k(TV(0), DP(0), fl[i]); map_4k(CV, (uint32_t)pg_a, fl[i]);
        map_4m(SV(1), RAM_BASE, fl[i]);
        sfence_all();
        if (fl[i] & PTE_U) csr_sstatus_set(SSTATUS_SUM);
        CHECK(probe(0, TV(0)) == 13 && pr_val == 0xdead0000u);
        CHECK(probe(1, TV(0)) == 15 && W32(DP(0)) == 0x77);
        CHECK(probe(2, CV) == 12);
        CHECK(probe(0, SV(1) + off) == 13);
        CHECK(probe(1, SV(1) + off) == 15 && W32(DP(1)) == 0x88);
        CHECK(probe(2, SV(1) + coff) == 12);
        csr_sstatus_clr(SSTATUS_SUM);
    }
    T_DONE("t_reserved_wnr");
}
// SPDX-License-Identifier: Apache-2.0
