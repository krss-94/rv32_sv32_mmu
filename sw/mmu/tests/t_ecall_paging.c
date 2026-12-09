/* ecall with paging on: from S (cause 9) and from U (cause 8, ends run_u), with warm and cold TLBs, at the first instruction of a freshly
 * mapped page and right after a faulting access; never counted as a page fault; sepc is the ecall itself. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    map_ucode(); map_4k(CV, (uint32_t)pg_a, F_RXAD); map_4k(TV(1), DP(1), F_RAD); sfence_all();
    uint32_t o1;
    for (int i = 0; i < 4; i++) {                                 /* S-mode ecall inside a mapped code page (pg_a: +4 is the ecall) */
        if (i & 1) sfence_all();
        tl_clear();
        CHECK(callv2(CV, 0, 0, &o1) == 0xA);
        CHECK(tl_n == 1 && tl_nfault == 0 && tl_log[0].cause == 9 && tl_log[0].epc == CV + 4 && tl_log[0].spp == 1);
    }
    for (int i = 0; i < 4; i++) {                                 /* U-mode ecall: U_NOP is the ecall, cold and warm */
        if (i & 1) sfence_all();
        tl_clear(); u_cause = 0;
        CHECK(run_u(U_NOP, 0x77, 0) == 0x77);
        CHECK(u_cause == 8 && u_epc == U_NOP && tl_nfault == 0 && tl_n == 1 && tl_log[0].spp == 0);
    }
    uint32_t pc = 0, v = 0x60;                                    /* S: a load fault, then an ecall: both traps in order, no mixing of causes */
    tl_clear();
    __asm__ volatile("la %[p],1f\n1: lw %[v],0(%[a])" : [p] "=&r"(pc), [v] "+r"(v) : [a] "r"(TV(3)) : "memory");
    CHECK(callv2(CV, 0, 0, &o1) == 0xA);
    CHECK(tl_n == 2 && tl_log[0].cause == 13 && tl_log[0].tval == TV(3) && tl_log[0].epc == pc && tl_log[1].cause == 9 && tl_log[1].epc == CV + 4);
    CHECK(tl_nfault == 1 && v == 0x60);
    tl_clear(); u_cause = 0;                                      /* U ecall right after the page was remapped without sfence of the stub page */
    map_4k(TV(2), DP(2), F_RAD); sfence_va(TV(2));
    CHECK(run_u(U_NOP, 5, 0) == 5 && u_cause == 8 && u_epc == U_NOP);
    CHECK(run_u(U_LD, TV(1), 0) == TV(1) && u_cause == 13);       /* U load of an S page faults; the ecall path still works afterwards */
    CHECK(run_u(U_NOP, 6, 0) == 6 && u_cause == 8);
    T_DONE("t_ecall_paging");
}
// SPDX-License-Identifier: Apache-2.0
