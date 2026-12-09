/* The instruction after a csrw satp is fetched through the NEW translation: pg_s0/pg_s1 sit at the same VA in two roots (ASID 1 / ASID 2) and
 * each begins with csrw satp,a1; the following li comes from whichever page the new root maps there. Also: same-value write, data access
 * right after the switch, and a fetch fault on the instruction after the write (new root has no mapping there). */
#include "../tl.h"
void s_main(void) {
    tl_setup();
    map_4k(CV, (uint32_t)pg_s0, F_RXAD); map_4k(TV(0), DP(0), F_RWAD);
    pt_use(1); build_identity_map(); map_4k(CV, (uint32_t)pg_s1, F_RXAD); map_4k(TV(0), DP(1), F_RWAD); pt_use(0);
    W32(DP(0)) = 0xA0; W32(DP(1)) = 0xB1;
    enable_paging(1);                                                 /* root 0, ASID 1 */
    uint32_t o1, s0 = satp_of(0, 1), s1 = satp_of(1, 2);
    for (int i = 0; i < 6; i++) {
        if (i == 3) sfence_all();
        tl_clear();
        CHECK(callv2(CV, 0, s1, &o1) == 0x20);                        /* pg_s0 switches to root 1: next li is pg_s1's */
        CHECK(csr_satp_r() == s1 && W32(TV(0)) == 0xB1);              /* data access right after the switch */
        CHECK(callv2(CV, 0, s0, &o1) == 0x10);                        /* and back */
        CHECK(csr_satp_r() == s0 && W32(TV(0)) == 0xA0 && tl_nfault == 0);
    }
    CHECK(callv2(CV, 0, s0, &o1) == 0x10 && csr_satp_r() == s0);      /* write of the unchanged value */
    pt_use(1); *pte_l0(CV) = 0; pt_use(0); sfence_va(CV);                          /* root 1: CV unmapped -> the instruction after the csrw faults */
    tl_clear();
    CHECK(callv2(CV, 0x33, s1, &o1) == 0x33);
    CHECK(tl_nfault == 1 && tl_log[0].cause == 12 && tl_log[0].tval == CV + 4 && tl_log[0].epc == CV + 4 && csr_satp_r() == s1);
    pt_use(1); map_4k(CV, (uint32_t)pg_s1, F_RXAD); pt_use(0); sfence_va(CV);
    tl_clear();
    CHECK(callv2(CV, 0, s0, &o1) == 0x10 && csr_satp_r() == s0 && tl_nfault == 0);
    T_DONE("t_satp_write_then_fetch");
}
// SPDX-License-Identifier: Apache-2.0
