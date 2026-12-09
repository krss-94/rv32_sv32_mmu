/* Instruction page faults and recovery: skipped via ra (default), map-and-retry from the handler, fault on the second page of a call that starts
 * in a mapped page, and the X / U permission variants. Every fault has tval == epc == the fetch address and no instruction of the target runs. */
#include "../tl.h"
static uint32_t fix_map(uint32_t c, uint32_t tv, uint32_t epc) {
    (void)epc;
    if (c != 12) return TL_SKIP;
    map_4k(tv & ~0xfffu, (uint32_t)pg_b, F_RXAD); sfence_va(tv);
    return TL_RETRY;
}
void s_main(void) {
    tl_setup(); enable_paging(1);
    uint32_t o1;
    for (int i = 0; i < 3; i++) {                                    /* unmapped target: back at the caller, a0 untouched */
        if (i == 2) sfence_all();
        tl_clear();
        CHECK(callv(CV, 0x55, 0) == 0x55);
        CHECK(tl_n == 1 && tl_nfault == 1 && tl_log[0].cause == 12 && tl_log[0].tval == CV && tl_log[0].epc == CV);
    }
    map_4k(CV, (uint32_t)pg_a, PTE_R | PTE_A | PTE_D); sfence_va(CV);              /* readable, not executable */
    CHECK(probe(2, CV) == 12 && pr_val == 0x0);
    map_4k(CV, (uint32_t)pg_a, PTE_R | PTE_X | PTE_U | PTE_A | PTE_D); sfence_va(CV);  /* U page: S may never fetch it (SUM irrelevant) */
    csr_sstatus_set(SSTATUS_SUM);
    CHECK(probe(2, CV) == 12);
    csr_sstatus_clr(SSTATUS_SUM);
    map_4k(CV, (uint32_t)pg_a, F_RXAD); sfence_va(CV);                              /* valid again: recovers */
    CHECK(probe(2, CV) == 0 && pr_val == 0xA);
    tl_fix = fix_map;                                                 /* map-and-retry */
    for (int i = 0; i < 3; i++) {
        tl_clear();
        CHECK(callv(CV + 0x2000u + 0x1000u * (uint32_t)i, 0, 0) == 0xB);
        CHECK(tl_nfault == 1 && tl_log[0].cause == 12 && tl_log[0].tval == CV + 0x2000u + 0x1000u * (uint32_t)i);
        CHECK(callv(CV + 0x2000u + 0x1000u * (uint32_t)i, 0, 0) == 0xB && tl_nfault == 1);   /* now a hit */
    }
    tl_clear();                                                       /* call starts in a mapped page, the next page is missing */
    CHECK(callv2(CV + 0xff8, 0, 5, &o1) == 0xB && o1 == 8);
    CHECK(tl_nfault == 1 && tl_log[0].cause == 12 && tl_log[0].tval == CV + 0x1000 && tl_log[0].epc == CV + 0x1000);
    T_DONE("t_ifetch_fault_recovery");
}
// SPDX-License-Identifier: Apache-2.0
