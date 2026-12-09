/* A fault on a wrong-path instruction must never be taken: the sequential fetch past a taken jump (page after pg_d unmapped) and loads/stores
 * in the shadow of a taken branch/jal/jalr to unmapped addresses leave no trap and no side effect. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(CV, (uint32_t)pg_d, F_RXAD);                           /* CV+0x1000 is V=0 */
    map_4k(TV(0), DP(0), F_RWAD); map_4k(TV(1), DP(1), F_RWAD);  /* TV(7) stays V=0 */
    sfence_all();
    uint32_t o1;
    for (int i = 0; i < 12; i++) {                                /* +0xff8: addi a1,1 ; +0xffc: j pg_d ; the word after is in the unmapped page */
        if (i == 6) sfence_all();
        tl_clear(); o1 = 0;
        uint32_t r = callv2(CV + 0xff8, 0, 5, &o1);
        CHECK(r == 0xD && o1 == 6 && tl_nfault == 0);
    }
    W32(DP(1)) = 0x77;
    uint32_t bad = TV(7), good = TV(1), x = 0xdead, tgt;
    for (int i = 0; i < 12; i++) {
        tl_clear();
        __asm__ volatile("beq zero, zero, 1f\n lw a2, 0(%[b])\n sw %[x], 0(%[g])\n lw a2, 4(%[b])\n 1: nop" :: [b] "r"(bad), [g] "r"(good), [x] "r"(x) : "a2", "memory");
        __asm__ volatile("jal zero, 1f\n lw a2, 0(%[b])\n sw %[x], 0(%[g])\n sw %[x], 0(%[b])\n 1: nop" :: [b] "r"(bad), [g] "r"(good), [x] "r"(x) : "a2", "memory");
        __asm__ volatile("la %[t], 1f\n jalr zero, 0(%[t])\n lw a2, 0(%[b])\n sw %[x], 0(%[g])\n 1: nop" : [t] "=&r"(tgt) : [b] "r"(bad), [g] "r"(good), [x] "r"(x) : "a2", "memory");
        CHECK(tl_nfault == 0 && W32(DP(1)) == 0x77);
    }
    T_DONE("t_fault_in_branch_shadow");
}
// SPDX-License-Identifier: Apache-2.0
