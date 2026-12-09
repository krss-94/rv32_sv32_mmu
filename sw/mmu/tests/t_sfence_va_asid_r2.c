/* _r2: identity superpage is G=1 so both ASIDs share ONE DTLB entry (4-entry TLB: working set must stay <= 4 or the round-robin victim evicts the entry under test).  sfence.vma va,asid: exactly one (page, ASID) pair is refreshed (the other pairs stay stale: RTL-only check). */
#include "../tl.h"
static void sw(int r, uint32_t asid) { csr_satp_w(satp_of(r, asid)); }
void s_main(void) {
    tl_init(); pt_init(); pt_use(0); map_4m(RAM_BASE, RAM_BASE, PTE_RWXAD | PTE_G); pt_use(1); map_4m(RAM_BASE, RAM_BASE, PTE_RWXAD | PTE_G);
    pt_use(0); map_4k(TV(0), DP(0), F_RWAD); map_4k(TV(1), DP(1), F_RWAD);
    pt_use(1); map_4k(TV(0), DP(2), F_RWAD);
    W32(DP(0)) = 0x100; W32(DP(1)) = 0x101; W32(DP(2)) = 0x102; W32(DP(4)) = 0x200; W32(DP(5)) = 0x201; W32(DP(6)) = 0x202;
    sw(0, 1); sfence_all();
    CHECK(W32(TV(0)) == 0x100 && W32(TV(1)) == 0x101);
    sw(1, 2);
    CHECK(W32(TV(0)) == 0x102);
    pt_use(0); *pte_l0(TV(0)) = PTE_OF(DP(4), F_RWAD | PTE_V); *pte_l0(TV(1)) = PTE_OF(DP(5), F_RWAD | PTE_V);
    pt_use(1); *pte_l0(TV(0)) = PTE_OF(DP(6), F_RWAD | PTE_V);
    sfence_va_asid(TV(0), 1);
    sw(0, 1);
    CHECK(W32(TV(0)) == 0x200);                                /* (TV0, ASID1) refreshed */
    CHECK_RTL(W32(TV(1)) == 0x101);                            /* (TV1, ASID1) stale */
    sw(1, 2);
    CHECK_RTL(W32(TV(0)) == 0x102);                            /* (TV0, ASID2) stale */
    sfence_all();
    sw(0, 1); CHECK(W32(TV(1)) == 0x201);
    sw(1, 2); CHECK(W32(TV(0)) == 0x202);
    T_DONE("t_sfence_va_asid_r2");
}
// SPDX-License-Identifier: Apache-2.0
