/* Page walks while the divider is busy: pg_m0/pg_m1 split a mul/div chain across a page boundary (ITLB miss behind a divide) and pg_m1 does a
 * load walk right behind it. Result checked against a C oracle in cold/warm TLB states; then a fetch fault and a load fault in the same window
 * must be precise (older divide committed, faulting load's rd untouched). */
#include "../tl.h"
static uint32_t oracle(uint32_t d, int stage) {                   /* stage 0: a0 at the page boundary; 1: final a0 with the loaded word d */
    uint32_t a2 = 12345, a3 = 67, a6 = 89, a0 = 0, a4, a5;
    a4 = a2 * a3; a5 = a4 / a6; a0 += a5; a5 = a4 % a6; a0 += a5;
    a5 = (uint32_t)((int32_t)a4 / (int32_t)a3); a0 += a5; a5 = a5 * a6; a0 += a5;
    a5 = (uint32_t)((int32_t)a4 % (int32_t)a2); a0 += a5;
    if (stage == 0) return a0;
    a5 = a4 / a6; a0 += a5; a0 += d; a5 = a4 % a3; a0 += a5; a5 = a2 * a3; a0 += a5;
    return a0;
}
static uint32_t at_fault_a0, at_fault_a5, at_fault_a7;
static uint32_t fix_snap(uint32_t c, uint32_t tv, uint32_t epc) {
    (void)tv; (void)epc;
    snap_frame(); at_fault_a0 = SNAP_A(0); at_fault_a5 = SNAP_A(5); at_fault_a7 = SNAP_A(7);
    return c == 12 ? TL_RA : TL_SKIP;
}
void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(CV, (uint32_t)pg_m0, F_RXAD); map_4k(CV + 0x1000, (uint32_t)pg_m1, F_RXAD); map_4k(MDATA_VA, DP(5), F_RWAD);
    W32(DP(5)) = 0x1234567u;
    uint32_t o1, exp = oracle(0x1234567u, 1);
    for (int i = 0; i < 3; i++) { sfence_all(); tl_clear(); CHECK(callv2(CV + 0xfb8, 0, 0, &o1) == exp && tl_nfault == 0); }   /* everything cold */
    tl_clear(); CHECK(callv2(CV + 0xfb8, 0, 0, &o1) == exp && tl_nfault == 0);                                                  /* warm */
    sfence_all(); (void)W32(MDATA_VA);                                                                                         /* data entry warm, ITLB cold */
    CHECK(callv2(CV + 0xfb8, 0, 0, &o1) == exp);
    sfence_all(); CHECK(callv2(CV + 0xfb8, 0, 0, &o1) == exp);
    /* fetch fault right behind the last divide */
    uint32_t a4 = 12345u * 67u;
    *pte_l0(CV + 0x1000) = 0; sfence_va(CV + 0x1000);
    tl_fix = fix_snap; tl_clear(); at_fault_a5 = 0;
    (void)callv2(CV + 0xfb8, 0, 0, &o1);
    CHECK(tl_nfault == 1 && tl_log[0].cause == 12 && tl_log[0].tval == CV + 0x1000 && tl_log[0].epc == CV + 0x1000);
    CHECK(at_fault_a5 == a4 / 89u && at_fault_a0 == oracle(0, 0) && at_fault_a7 == MDATA_VA);   /* divide committed, nothing after it ran */
    /* load fault on the data walk behind the divide: skipped load leaves a5 (= the divu result) in place */
    map_4k(CV + 0x1000, (uint32_t)pg_m1, F_RXAD); *pte_l0(MDATA_VA) = 0; sfence_all();
    tl_clear();
    CHECK(callv2(CV + 0xfb8, 0, 0, &o1) == oracle(a4 / 89u, 1));
    CHECK(tl_nfault == 1 && tl_log[0].cause == 13 && tl_log[0].tval == MDATA_VA && tl_log[0].epc == CV + 0x1000 + 4);
    tl_fix = 0; map_4k(MDATA_VA, DP(5), F_RWAD); sfence_all(); tl_clear();
    CHECK(callv2(CV + 0xfb8, 0, 0, &o1) == exp && tl_nfault == 0);
    T_DONE("t_ptw_during_muldiv_stall");
}
// SPDX-License-Identifier: Apache-2.0
