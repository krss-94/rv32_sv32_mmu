/* SUM: S-mode loads/stores to U pages need sstatus.SUM; an S fetch from a U page never works; U mode ignores SUM.
 * SUM is a live permission bit: an entry cached while SUM=1 must fault again once SUM is cleared (no sfence). */
#include "../tl.h"
void s_main(void) {
    tl_setup(); map_ucode(); enable_paging(1);
    CHECK(perm_sweep(0, 1, 1, 0) == 0);
    CHECK(perm_sweep(1, 1, 1, 0) == 0);
    CHECK(perm_sweep(2, 1, 1, 0) == 0);
    CHECK(perm_sweep(0, 0, 1, 0) == 0);
    CHECK(perm_sweep(1, 0, 1, 0) == 0);
    CHECK(perm_sweep(0, 1, 0, 0) == 0);
    map_4k(TV(1), DP(1), PTE_FLAGS(1, 1, 0, 1)); W32(DP(1)) = 0x1234;
    map_4k(TV(2), DP(2), F_RWAD); W32(DP(2)) = 0x4321;
    sfence_all();
    csr_sstatus_clr(SSTATUS_SUM);
    CHECK(probe(0, TV(1)) == 13 && pr_val == 0xdead0000u);
    csr_sstatus_set(SSTATUS_SUM);
    CHECK(probe(0, TV(1)) == 0 && pr_val == 0x1234);          /* fills the TLB while SUM=1 */
    csr_sstatus_clr(SSTATUS_SUM);
    CHECK(probe(0, TV(1)) == 13);                              /* same entry, SUM now 0: must fault, no sfence */
    csr_sstatus_set(SSTATUS_SUM);
    CHECK(probe(1, TV(1)) == 0);
    csr_sstatus_clr(SSTATUS_SUM);
    CHECK(probe(1, TV(1)) == 15);
    csr_sstatus_set(SSTATUS_SUM);
    CHECK(probe(0, TV(2)) == 0 && pr_val == 0x4321);           /* SUM does not matter for S pages */
    csr_sstatus_clr(SSTATUS_SUM);
    CHECK(probe(0, TV(2)) == 0 && probe(1, TV(2)) == 0);
    csr_sstatus_set(SSTATUS_SUM);                              /* U mode: SUM has no effect, S-only page still faults */
    run_u(U_LD, TV(2), 0);
    CHECK(u_cause == 13 && u_tval == TV(2));
    run_u(U_LD, TV(1), 0);
    CHECK(u_cause == 8);
    csr_sstatus_clr(SSTATUS_SUM);
    T_DONE("t_sum_on_off");
}
// SPDX-License-Identifier: Apache-2.0
