/* Store page faults fixed by the handler and retried: V=0 (demand map), read-only (grant W), D=0 (set D); sub-word stores; a skipped store
 * leaves memory untouched and a later store lands. Each recovered store faults exactly once and writes exactly its bytes. */
#include "../tl.h"
static uint32_t next_dp;
static uint32_t fix_st(uint32_t c, uint32_t tv, uint32_t epc) {
    (void)epc;
    if (c != 15) return TL_SKIP;
    uint32_t *p = pte_l0(tv);
    if (!p) return TL_SKIP;
    if (!(*p & PTE_V)) *p = PTE_OF(DP(next_dp++), PTE_V | F_RWAD);
    else *p |= PTE_W | PTE_A | PTE_D;
    sfence_va(tv);
    return TL_RETRY;
}
static void make_ro(uint32_t i) { map_4k(TV(i), DP(i), F_RAD); sfence_va(TV(i)); }
void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(TV(0), DP(0), F_RWAD); sfence_all();                       /* gives TV(*) an L0 table */
    tl_fix = fix_st; next_dp = 1;
    for (uint32_t i = 1; i <= 4; i++) {                               /* V=0: demand mapped, retried */
        uint32_t pc = 0; tl_clear();
        ST_AT(0x100u + i, TV(i), pc);
        CHECK(tl_n == 1 && tl_log[0].cause == 15 && tl_log[0].tval == TV(i) && tl_log[0].epc == pc);
        CHECK(W32(DP(i)) == 0x100u + i && W32(TV(i)) == 0x100u + i);
    }
    W32(DP(6)) = 0x11; make_ro(6); tl_clear();                        /* read-only: W granted */
    { uint32_t pc = 0; ST_AT(0x222u, TV(6), pc); CHECK(tl_n == 1 && tl_log[0].cause == 15 && tl_log[0].epc == pc); }
    CHECK(W32(DP(6)) == 0x222u);
    map_4k(TV(7), DP(7), PTE_R | PTE_W | PTE_A); sfence_va(TV(7)); tl_clear();   /* D=0: D set, retried */
    { uint32_t pc = 0; ST_AT(0x333u, TV(7), pc); CHECK(tl_n == 1 && tl_log[0].cause == 15 && tl_log[0].tval == TV(7)); }
    CHECK(W32(DP(7)) == 0x333u);
    W32(DP(6)) = 0; make_ro(6); tl_clear();                           /* sub-word stores */
    __asm__ volatile("sb %[x], 1(%[a])" :: [x] "r"(0xABu), [a] "r"(TV(6)) : "memory");
    CHECK(tl_n == 1 && tl_log[0].cause == 15 && tl_log[0].tval == TV(6) + 1 && W32(DP(6)) == 0x0000AB00u);
    make_ro(6); tl_clear();
    __asm__ volatile("sh %[x], 2(%[a])" :: [x] "r"(0xCDEFu), [a] "r"(TV(6)) : "memory");
    CHECK(tl_n == 1 && tl_log[0].tval == TV(6) + 2 && W32(DP(6)) == 0xCDEFAB00u);
    tl_fix = 0; W32(DP(6)) = 0x77; make_ro(6); tl_clear();            /* skipped store: memory untouched, then a later store lands */
    { uint32_t pc = 0; ST_AT(0x999u, TV(6), pc); CHECK(tl_n == 1 && tl_log[0].cause == 15 && tl_log[0].epc == pc); }
    CHECK(W32(DP(6)) == 0x77u);
    map_4k(TV(6), DP(6), F_RWAD); sfence_va(TV(6)); tl_clear();
    W32(TV(6)) = 0x999u; CHECK(W32(DP(6)) == 0x999u && tl_n == 0);
    T_DONE("t_store_fault_recovery");
}
// SPDX-License-Identifier: Apache-2.0
