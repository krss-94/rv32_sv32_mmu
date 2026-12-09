/* _r2: identity superpage is G=1 so both ASIDs share ONE DTLB entry (4-entry TLB: working set must stay <= 4 or the round-robin victim evicts the entry under test).  G=1 leaves match every ASID; non-global leaves do not. RTL-only: sfence.vma with an ASID keeps global entries (Spike flushes all). */
#include "../tl.h"
static void sw(int r, uint32_t asid) { csr_satp_w(satp_of(r, asid)); }
void s_main(void) {
    tl_init(); pt_init(); pt_use(0); map_4m(RAM_BASE, RAM_BASE, PTE_RWXAD | PTE_G); pt_use(1); map_4m(RAM_BASE, RAM_BASE, PTE_RWXAD | PTE_G);
    pt_use(0); map_4k(TV(0), DP(0), F_RWAD | PTE_G); map_4k(TV(1), DP(1), F_RWAD); map_4k(CV, (uint32_t)pg_a, F_RXAD | PTE_G);
    pt_use(1); map_4k(TV(0), DP(0), F_RWAD | PTE_G); map_4k(TV(1), DP(2), F_RWAD); map_4k(CV, (uint32_t)pg_a, F_RXAD | PTE_G);
    W32(DP(0)) = 0xA0; W32(DP(1)) = 0xA1; W32(DP(2)) = 0xA2; W32(DP(3)) = 0xA3; W32(DP(4)) = 0xA4;
    sw(0, 1); sfence_all();
    CHECK(W32(TV(0)) == 0xA0 && W32(TV(1)) == 0xA1 && callv(CV, 0, 0) == 0xA);
    sw(1, 2);
    CHECK(W32(TV(0)) == 0xA0 && W32(TV(1)) == 0xA2 && callv(CV, 0, 0) == 0xA);   /* global entry reused, non-global is per ASID */
    sw(0, 1);
    CHECK(W32(TV(1)) == 0xA1);
    /* change a global and a non-global PTE (no sfence) */
    pt_use(0); *pte_l0(TV(0)) = PTE_OF(DP(3), F_RWAD | PTE_G | PTE_V); *pte_l0(TV(1)) = PTE_OF(DP(4), F_RWAD | PTE_V);
    pt_use(1); *pte_l0(TV(0)) = PTE_OF(DP(3), F_RWAD | PTE_G | PTE_V);
    sfence_asid(1);                                            /* flush ASID-1 non-global entries only */
    CHECK(W32(TV(1)) == 0xA4);                                 /* non-global of ASID 1: refreshed */
    CHECK_RTL(W32(TV(0)) == 0xA0);                             /* global entry survived the ASID-scoped fence */
    sfence_all();
    CHECK(W32(TV(0)) == 0xA3);
    sw(1, 2);
    CHECK(W32(TV(0)) == 0xA3 && W32(TV(1)) == 0xA2);
    T_DONE("t_global_pages_r2");
}
// SPDX-License-Identifier: Apache-2.0
