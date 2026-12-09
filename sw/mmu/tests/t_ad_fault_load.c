/* Svade: a load through a leaf with A=0 takes a load page fault (13); hardware must not update the PTE or touch memory. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); map_ucode(); enable_paging(1);
    W32(DP(0)) = 0x1357;
    map_4k(TV(0), DP(0), PTE_R | PTE_W | PTE_D);               /* A=0, D=1 */
    map_4k(TV(1), DP(0), PTE_R);                               /* A=0, D=0 */
    map_4k(TV(2), DP(0), PTE_U | PTE_R | PTE_D);
    sfence_all();
    CHECK(probe(0, TV(0)) == 13 && pr_val == 0xdead0000u);
    CHECK(*pte_l0(TV(0)) == PTE_OF(DP(0), PTE_R | PTE_W | PTE_D | PTE_V));   /* PTE untouched */
    CHECK(probe(0, TV(1)) == 13);
    CHECK(*pte_l0(TV(1)) == PTE_OF(DP(0), PTE_R | PTE_V));
    CHECK(probe(1, TV(1)) == 15 && W32(DP(0)) == 0x1357);      /* store with A=0 faults as a store fault */
    CHECK(probe(1, TV(0)) == 15 && W32(DP(0)) == 0x1357);
    run_u(U_LD, TV(2), 0);
    CHECK(u_cause == 13 && u_tval == TV(2));
    *pte_l0(TV(0)) |= PTE_A;                                   /* software sets A, retry works (no TLB entry was made for the fault) */
    CHECK(probe(0, TV(0)) == 0 && pr_val == 0x1357);
    CHECK(*pte_l0(TV(2)) == PTE_OF(DP(0), PTE_U | PTE_R | PTE_D | PTE_V));
    T_DONE("t_ad_fault_load");
}
// SPDX-License-Identifier: Apache-2.0
