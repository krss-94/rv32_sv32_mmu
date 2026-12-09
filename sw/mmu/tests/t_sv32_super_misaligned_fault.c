/* A superpage leaf whose PPN[0] != 0 is a page fault for load, store and fetch; an aligned neighbour works. */
#include "../tl.h"
void s_main(void) {
    tl_setup();
    W32(DP(0)) = 0x0123u;
    uint32_t bad[3] = { (RAM_BASE >> 12) + 1, (RAM_BASE >> 12) + 0x200, (RAM_BASE >> 12) + 0x3ff };   /* PPN[0] = 1, 0x200, 0x3ff */
    for (int k = 0; k < 3; k++) *pte_l1(SV(k)) = (bad[k] << 10) | PTE_RWXAD | PTE_V;
    map_4m(SV(4), RAM_BASE, PTE_RWXAD);
    enable_paging(1);
    for (int k = 0; k < 3; k++) {
        uint32_t va = SV(k) + 0x40, v = 0x7777u, pc = 0, x = 0x9999u, pc2 = 0;
        tl_clear();
        LD_AT(v, va, pc);
        ST_AT(x, va, pc2);
        uint32_t r = callv(va, 0, 0);
        CHECK(tl_n == 3 && tl_nfault == 3);
        CHECK(tl_log[0].cause == 13 && tl_log[0].tval == va && tl_log[0].epc == pc && v == 0x7777u);
        CHECK(tl_log[1].cause == 15 && tl_log[1].tval == va && tl_log[1].epc == pc2);
        CHECK(tl_log[2].cause == 12 && tl_log[2].tval == va && tl_log[2].epc == va && r == 0);
    }
    tl_clear();
    CHECK(W32(SV(4) + (DP(0) - RAM_BASE)) == 0x0123u && tl_n == 0);
    T_DONE("t_sv32_super_misaligned_fault");
}
// SPDX-License-Identifier: Apache-2.0
