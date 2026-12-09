/* sfence.vma zero,asid: all non-global entries of that ASID go, other ASIDs keep theirs (RTL-only check). */
#include "../tl.h"
static void sw(int r, uint32_t asid) { csr_satp_w(satp_of(r, asid)); }
void s_main(void) {
    tl_init(); pt_init(); pt_use(0); build_identity_map(); pt_use(1); build_identity_map();
    pt_use(0); map_4k(TV(0), DP(0), F_RWAD);
    pt_use(1); map_4k(TV(0), DP(1), F_RWAD);
    W32(DP(0)) = 0x100; W32(DP(1)) = 0x101; W32(DP(4)) = 0x200; W32(DP(5)) = 0x201;
    sw(0, 1); sfence_all(); CHECK(W32(TV(0)) == 0x100);
    sw(1, 2);                 CHECK(W32(TV(0)) == 0x101);
    pt_use(0); *pte_l0(TV(0)) = PTE_OF(DP(4), F_RWAD | PTE_V);
    pt_use(1); *pte_l0(TV(0)) = PTE_OF(DP(5), F_RWAD | PTE_V);
    sfence_asid(1);
    sw(0, 1);
    CHECK(W32(TV(0)) == 0x200);                                /* ASID 1 flushed */
    sw(1, 2);
    CHECK_RTL(W32(TV(0)) == 0x101);                            /* ASID 2 still cached */
    sfence_asid(2);
    CHECK(W32(TV(0)) == 0x201);
    T_DONE("t_sfence_asid");
}
// SPDX-License-Identifier: Apache-2.0
