/* MXR: loads from execute-only pages succeed with sstatus.MXR=1; stores and fetch rules unchanged; MXR is live (cached entries). */
#include "../tl.h"
void s_main(void) {
    tl_setup(); map_ucode(); enable_paging(1);
    CHECK(perm_sweep(0, 1, 0, 1) == 0);
    CHECK(perm_sweep(0, 1, 1, 1) == 0);
    CHECK(perm_sweep(0, 0, 0, 1) == 0);
    CHECK(perm_sweep(0, 0, 1, 1) == 0);
    CHECK(perm_sweep(1, 1, 0, 1) == 0);
    CHECK(perm_sweep(1, 0, 0, 1) == 0);
    CHECK(perm_sweep(2, 1, 0, 1) == 0);
    CHECK(perm_sweep(2, 0, 0, 1) == 0);
    map_4k(TV(1), DP(1), F_XAD); W32(DP(1)) = 0x55;
    map_4k(TV(2), DP(2), F_RXAD); W32(DP(2)) = 0x66;
    map_4k(TV(3), DP(3), PTE_FLAGS(0, 0, 1, 1)); W32(DP(3)) = 0x77;
    map_4k(CV, (uint32_t)pg_a, F_XAD);
    sfence_all();
    csr_sstatus_clr(SSTATUS_MXR | SSTATUS_SUM);
    CHECK(probe(0, TV(1)) == 13);
    csr_sstatus_set(SSTATUS_MXR);
    CHECK(probe(0, TV(1)) == 0 && pr_val == 0x55);
    csr_sstatus_clr(SSTATUS_MXR);
    CHECK(probe(0, TV(1)) == 13);                              /* cached under MXR=1: must fault again */
    csr_sstatus_set(SSTATUS_MXR);
    CHECK(probe(1, TV(1)) == 15);                              /* MXR never grants stores */
    CHECK(probe(0, TV(2)) == 0 && pr_val == 0x66);
    csr_sstatus_clr(SSTATUS_MXR);
    CHECK(probe(0, TV(2)) == 0 && pr_val == 0x66);
    CHECK(probe(2, CV) == 0 && pr_val == 0xA);                 /* execute-only page fetches with MXR 0 and 1 */
    csr_sstatus_set(SSTATUS_MXR);
    CHECK(probe(2, CV) == 0 && pr_val == 0xA);
    CHECK(probe(0, TV(3)) == 13);                              /* U page, SUM=0: MXR does not help */
    csr_sstatus_set(SSTATUS_SUM);
    CHECK(probe(0, TV(3)) == 0 && pr_val == 0x77);
    csr_sstatus_clr(SSTATUS_MXR | SSTATUS_SUM);
    T_DONE("t_mxr_on_off");
}
// SPDX-License-Identifier: Apache-2.0
