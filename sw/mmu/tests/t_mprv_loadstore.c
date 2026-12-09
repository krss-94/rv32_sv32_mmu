/* mstatus.MPRV with MPP=S/U/M: loads and stores use the MPP translation (M: none); faults report the right cause/tval; fetch is unaffected.
 * Accesses run in M mode through the M service (S executes mret -> m_trap). RAM is mapped with 4 KiB pages so VA DP(3) can alias PA DP(4). */
#include "../tl.h"
void s_main(void) {
    tl_init(); pt_init(); build_identity_4k();
    map_4k(DP(3), DP(4), F_RWAD);                              /* VA DP(3) -> PA DP(4) */
    map_4k(TV(0), DP(0), F_RWAD); map_4k(TV(1), DP(1), PTE_FLAGS(1, 1, 0, 1)); map_4k(TV(2), DP(2), PTE_FLAGS(1, 1, 0, 0));
    W32(DP(0)) = 0xAB; W32(DP(1)) = 0xBC; W32(DP(2)) = 0xCD; W32(DP(3)) = 0x33; W32(DP(4)) = 0x44;
    enable_paging(1);
    uint32_t c, t, v;
    v = mprv_ld(DP(3), 1, &c, &t); CHECK(v == 0x44 && c == 0xffffffffu);   /* S translation */
    v = mprv_ld(DP(3), 3, &c, &t); CHECK(v == 0x33 && c == 0xffffffffu);   /* MPP=M: untranslated */
    v = mprv_ld(DP(3), 0, &c, &t); CHECK(c == 13 && t == DP(3));           /* U view: RAM pages are not U */
    CHECK(W32(DP(3)) == 0x44);                                              /* plain S access still translated */
    v = mprv_ld(TV(0), 1, &c, &t); CHECK(v == 0xAB && c == 0xffffffffu);
    mprv_st(TV(0), 1, 0xCD, &c, &t); CHECK(c == 0xffffffffu && W32(DP(0)) == 0xCD);
    mprv_st(DP(3), 3, 0x55, &c, &t); CHECK(c == 0xffffffffu);
    v = mprv_ld(DP(3), 3, &c, &t); CHECK(v == 0x55);
    CHECK(W32(DP(4)) == 0x44);                                              /* the translated alias page was not touched by the M store */
    v = mprv_ld(TV(5), 1, &c, &t); CHECK(v == 0xdead0000u && c == 13 && t == TV(5));
    mprv_st(TV(5), 1, 1, &c, &t);  CHECK(c == 15 && t == TV(5));
    v = mprv_ld(TV(0), 0, &c, &t); CHECK(c == 13 && t == TV(0));           /* U view of an S page */
    v = mprv_ld(TV(1), 0, &c, &t); CHECK(v == 0xBC && c == 0xffffffffu);   /* U view of a U page */
    csr_sstatus_clr(SSTATUS_SUM);
    v = mprv_ld(TV(1), 1, &c, &t); CHECK(c == 13 && t == TV(1));           /* S view of a U page needs SUM */
    csr_sstatus_set(SSTATUS_SUM);
    v = mprv_ld(TV(1), 1, &c, &t); CHECK(v == 0xBC && c == 0xffffffffu);
    csr_sstatus_clr(SSTATUS_SUM);
    v = mprv_ld(TV(2), 1, &c, &t); CHECK(v == 0xCD && c == 0xffffffffu);   /* MPRV state is gone again: normal S load afterwards */
    CHECK(W32(TV(0)) == 0xCD);
    T_DONE("t_mprv_loadstore");
}
// SPDX-License-Identifier: Apache-2.0
