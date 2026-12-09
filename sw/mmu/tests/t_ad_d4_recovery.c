/* D4 (invalidate + re-walk): an entry cached with D=0 must not make a store fault forever once software sets D. Store faults (15),
 * the handler sets D (NO sfence) and retries: the store lands exactly once. Also: software sets D / A with no fault in between. */
#include "../tl.h"
static uint32_t fix_d(uint32_t c, uint32_t tv, uint32_t epc) {
    (void)epc;
    if (c == 15) { *pte_l0(tv) |= PTE_D; return TL_RETRY; }
    if (c == 13) { *pte_l0(tv) |= PTE_A; return TL_RETRY; }
    return TL_SKIP;
}
void s_main(void) {
    tl_setup(); enable_paging(1);
    W32(DP(0)) = 0x11;
    map_4k(TV(0), DP(0), PTE_R | PTE_W | PTE_A);
    sfence_all();
    CHECK(probe(0, TV(0)) == 0 && pr_val == 0x11);              /* entry cached with D=0 */
    tl_fix = fix_d; tl_clear();
    uint32_t pc = 0;
    ST_AT(0x22u, TV(0), pc);
    CHECK(tl_n == 1 && tl_log[0].cause == 15 && tl_log[0].tval == TV(0) && tl_log[0].epc == pc);
    CHECK(W32(DP(0)) == 0x22 && (*pte_l0(TV(0)) & PTE_D));
    tl_fix = 0;
    map_4k(TV(1), DP(1), PTE_R | PTE_W | PTE_A);                /* software sets D before any store, no sfence, no fault */
    W32(DP(1)) = 0x33;
    sfence_va(TV(1));
    CHECK(probe(0, TV(1)) == 0 && pr_val == 0x33);
    *pte_l0(TV(1)) |= PTE_D;
    CHECK(probe(1, TV(1)) == 0 && W32(DP(1)) == (0x5a5a0000u ^ TV(1)));
    tl_fix = fix_d;                                             /* A=0 load fault, handler sets A, retry, no sfence */
    map_4k(TV(2), DP(2), PTE_R | PTE_W | PTE_D); W32(DP(2)) = 0x44; sfence_va(TV(2));
    tl_clear();
    uint32_t v = 0; LD_AT(v, TV(2), pc);
    CHECK(tl_n == 1 && tl_log[0].cause == 13 && v == 0x44);
    for (int i = 3; i < 8; i++) {                               /* repeat the store-fault recovery on several pages */
        map_4k(TV(i), DP(i), PTE_R | PTE_W | PTE_A); W32(DP(i)) = i; sfence_va(TV(i));
        (void)probe(0, TV(i));
        tl_fix = fix_d; tl_clear(); ST_AT(0x100u + i, TV(i), pc);
        CHECK(tl_n == 1 && tl_log[0].cause == 15 && W32(DP(i)) == 0x100u + i);
    }
    T_DONE("t_ad_d4_recovery");
}
// SPDX-License-Identifier: Apache-2.0
