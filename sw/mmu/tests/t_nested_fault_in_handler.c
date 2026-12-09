/* Traps taken while the S handler itself runs (tl_fix executes on the trap stack with SIE=0, SPP=1). The nested trap enters on the interrupted
 * context's sp (sscratch swap), logs, is skipped and srets, which leaves SPP=0: the hook therefore saves sstatus before the nested traps and
 * restores it afterwards, otherwise the outer sret would drop to U. Nested kinds: load fault, store fault, ecall. Repeated, then normal code. */
#include "../tl.h"
static volatile uint32_t depth, nest_pc0, nest_pc1, nest_got;
static uint32_t fix_nest(uint32_t c, uint32_t tv, uint32_t epc) {
    (void)tv; (void)epc;
    if (depth) return TL_SKIP;                                   /* nested trap: skip the access */
    if (c != 13 && c != 15) return c == 12 ? TL_RA : TL_SKIP;
    uint32_t ss; __asm__ volatile("csrr %0, sstatus" : "=r"(ss));
    uint32_t got = 0x77, pc1 = 0, pc2 = 0;
    depth = 1;
    LD_AT(got, TV(5), pc1);                                      /* V=0: nested load fault */
    ST_AT(0x55u, TV(1), pc2);                                    /* RO page: nested store fault */
    __asm__ volatile("ecall" ::: "memory");                      /* nested ecall */
    depth = 0;
    nest_pc0 = pc1; nest_pc1 = pc2; nest_got = got;
    __asm__ volatile("csrw sstatus, %0" :: "r"(ss) : "memory");
    return TL_SKIP;
}
void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(TV(0), DP(0), F_RWAD); map_4k(TV(1), DP(1), F_RAD); map_4k(CV, (uint32_t)pg_a, F_RXAD);
    W32(DP(1)) = 0x600du; W32(DP(0)) = 0x42; sfence_all();
    tl_fix = fix_nest;
    for (int i = 0; i < 4; i++) {
        uint32_t v = 0x70, pc = 0;
        tl_clear(); depth = 0;
        if (i & 1) { ST_AT(0x99u, TV(4), pc); }                  /* outer store fault on alternate rounds */
        else       { LD_AT(v, TV(4), pc); CHECK(v == 0x70); }
        CHECK(tl_n == 4 && tl_nfault == 3);
        CHECK(tl_log[0].cause == ((i & 1) ? 15u : 13u) && tl_log[0].tval == TV(4) && tl_log[0].epc == pc && tl_log[0].spp == 1);
        CHECK(tl_log[1].cause == 13 && tl_log[1].tval == TV(5) && tl_log[1].epc == nest_pc0 && tl_log[1].spp == 1);
        CHECK(tl_log[2].cause == 15 && tl_log[2].tval == TV(1) && tl_log[2].epc == nest_pc1 && tl_log[2].spp == 1);
        CHECK(tl_log[3].cause == 9 && tl_log[3].spp == 1);
        CHECK(nest_got == 0x77 && W32(DP(1)) == 0x600du && depth == 0 && u_cause == 0);
    }
    tl_fix = 0; tl_clear();                                       /* still in S, translation and trap machinery intact */
    CHECK(W32(TV(0)) == 0x42 && callv(CV, 0, 0) == 0xA && tl_nfault == 0);
    T_DONE("t_nested_fault_in_handler");
}
// SPDX-License-Identifier: Apache-2.0
