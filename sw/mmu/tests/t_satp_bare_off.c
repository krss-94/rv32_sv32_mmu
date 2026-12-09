/* satp.MODE = Bare while translation was on: VA == PA again (no translation, no faults), page tables ignored; switching back on needs the
 * sfence the test issues and then sees the page-table state at that moment (a PTE changed while Bare is picked up). */
#include "../tl.h"
void s_main(void) {
    tl_setup(); map_4k(TV(0), DP(0), F_RWAD); map_4k(CV, (uint32_t)pg_a, F_RXAD);
    W32(DP(0)) = 0xA1; W32(DP(1)) = 0xC3; enable_paging(1);
    uint32_t sv = csr_satp_r(), o1;
    CHECK(W32(TV(0)) == 0xA1 && callv2(CV, 0, 0, &o1) == 0xA);
    for (int i = 0; i < 3; i++) {
        csr_satp_w(0); sfence_all();
        CHECK((csr_satp_r() >> 31) == 0);
        W32(DP(0)) = 0xB2u + (uint32_t)i; CHECK(W32(DP(0)) == 0xB2u + (uint32_t)i);   /* physical access to the page TV(0) mapped */
        CHECK(callv2((uint32_t)pg_a, 0, 0, &o1) == 0xA);                              /* fetch at the physical address */
        *pte_l0(TV(0)) = PTE_OF(DP(1), PTE_V | F_RWAD);                               /* remap TV(0) -> DP(1) while Bare */
        csr_satp_w(sv); sfence_all();
        CHECK((csr_satp_r() >> 31) == 1);
        CHECK(W32(TV(0)) == 0xC3 && W32(CV) == W32((uint32_t)pg_a));
        *pte_l0(TV(0)) = PTE_OF(DP(0), PTE_V | F_RWAD); sfence_all();
        CHECK(W32(TV(0)) == 0xB2u + (uint32_t)i);
    }
    csr_satp_w(0x003f0000u | (root_pa() >> 12)); sfence_all();     /* Bare with non-zero ASID/PPN fields: still Bare */
    CHECK((csr_satp_r() >> 31) == 0 && W32(DP(0)) == 0xB2u + 2u);
    csr_satp_w(sv); sfence_all();
    CHECK(W32(TV(0)) == 0xB2u + 2u && tl_nfault == 0);
    T_DONE("t_satp_bare_off");
}
// SPDX-License-Identifier: Apache-2.0
