/* Consecutive faulting instructions, each trapped, skipped and logged precisely (epc advances by 4, tval per access, rd's untouched);
 * fault/ok/fault/ok interleaving; use of a skipped load's rd by the next instruction; tight fault loops mixing load/store/fetch causes. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(TV(0), DP(0), F_RWAD); map_4k(TV(1), DP(1), F_RAD);   /* TV(0) RW ok; TV(1) RO; TV(4..7) V=0 */
    W32(DP(0)) = 0x11; W32(DP(0) + 4) = 0x12; W32(DP(1)) = 0x21; sfence_all();
    uint32_t pc = 0, v0 = 0x70, v1 = 0x71, v2 = 0x72, v3 = 0x73, x = 0x5a;
    tl_clear();
    __asm__ volatile("la %[p],1f\n1: lw %[a],0(%[w])\n lw %[b],4(%[w])\n lw %[c],8(%[w])\n lw %[d],12(%[w])"
                     : [p] "=&r"(pc), [a] "+r"(v0), [b] "+r"(v1), [c] "+r"(v2), [d] "+r"(v3) : [w] "r"(TV(4)) : "memory");
    CHECK(tl_n == 4 && v0 == 0x70 && v1 == 0x71 && v2 == 0x72 && v3 == 0x73);
    for (uint32_t i = 0; i < 4; i++) CHECK(tl_log[i].cause == 13 && tl_log[i].epc == pc + 4 * i && tl_log[i].tval == TV(4) + 4 * i);
    tl_clear();                                                    /* store(RO) / load(V=0) / store / load : causes 15 13 15 13 */
    __asm__ volatile("la %[p],1f\n1: sw %[x],0(%[r])\n lw %[a],0(%[w])\n sw %[x],4(%[r])\n lw %[b],4(%[w])"
                     : [p] "=&r"(pc), [a] "+r"(v0), [b] "+r"(v1) : [x] "r"(x), [r] "r"(TV(1)), [w] "r"(TV(5)) : "memory");
    CHECK(tl_n == 4 && tl_log[0].cause == 15 && tl_log[1].cause == 13 && tl_log[2].cause == 15 && tl_log[3].cause == 13);
    for (uint32_t i = 0; i < 4; i++) CHECK(tl_log[i].epc == pc + 4 * i);
    CHECK(tl_log[0].tval == TV(1) && tl_log[1].tval == TV(5) && tl_log[2].tval == TV(1) + 4 && tl_log[3].tval == TV(5) + 4 && W32(DP(1)) == 0x21);
    v0 = 0x70; v1 = 0x71; v2 = 0x72; v3 = 0x73; tl_clear();       /* fault, ok, fault, ok */
    __asm__ volatile("la %[p],1f\n1: lw %[a],0(%[bad])\n lw %[b],0(%[ok])\n lw %[c],0(%[bad])\n lw %[d],4(%[ok])"
                     : [p] "=&r"(pc), [a] "+r"(v0), [b] "+r"(v1), [c] "+r"(v2), [d] "+r"(v3) : [bad] "r"(TV(6)), [ok] "r"(TV(0)) : "memory");
    CHECK(tl_n == 2 && tl_log[0].epc == pc && tl_log[1].epc == pc + 8 && v0 == 0x70 && v1 == 0x11 && v2 == 0x72 && v3 == 0x12);
    v0 = 0x70; v1 = 0; tl_clear();                                 /* the next instruction reads the (unchanged) rd of the skipped load */
    __asm__ volatile("1: lw %[a],0(%[bad])\n add %[b],%[a],%[a]" : [a] "+r"(v0), [b] "+r"(v1) : [bad] "r"(TV(7)) : "memory");
    CHECK(tl_n == 1 && v0 == 0x70 && v1 == 0xE0);
    tl_clear();                                                    /* tight fault loop across kinds */
    uint32_t good = 0;
    for (int i = 0; i < 24; i++) {
        uint32_t k = i % 3, r;
        if (k == 0) { r = probe(0, TV(4) + 4 * (uint32_t)i); good += (r == 13 && pr_val == 0xdead0000u); }
        else if (k == 1) { r = probe(1, TV(1) + 4 * (uint32_t)i); good += (r == 15); }
        else { r = probe(2, CV + 0x1000 * (uint32_t)i); good += (r == 12); }
    }
    CHECK(good == 24 && W32(DP(1)) == 0x21);
    T_DONE("t_back_to_back_faults");
}
// SPDX-License-Identifier: Apache-2.0
