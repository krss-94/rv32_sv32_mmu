/* A data page fault right behind mul/div/divu/rem/remu (and one instruction later): precise. The older result is committed, the faulting load's
 * rd is untouched, the faulting store writes nothing, the instruction after the fault runs exactly once after the handler skips. */
#include "../tl.h"
#define X 827115u
#define Y 89u
#define LD_OP(OPN, GAP) __asm__ volatile("la %[p],1f\n" OPN " %[q],%[x],%[y]\n" GAP "1: lw %[l],0(%[a])\n addi %[c],%[c],1" \
    : [p] "=&r"(pc), [q] "+&r"(q), [l] "+r"(l), [c] "+r"(c) : [x] "r"(X), [y] "r"(Y), [a] "r"(bad) : "memory")
#define ST_OP(OPN, GAP) __asm__ volatile("la %[p],1f\n" OPN " %[q],%[x],%[y]\n" GAP "1: sw %[q],0(%[a])\n addi %[c],%[c],1" \
    : [p] "=&r"(pc), [q] "+&r"(q), [c] "+r"(c) : [x] "r"(X), [y] "r"(Y), [a] "r"(ro) : "memory")
static uint32_t expect_of(int op) {
    switch (op) { case 0: return X * Y; case 1: return (uint32_t)((int32_t)X / (int32_t)Y); case 2: return X / Y;
                  case 3: return (uint32_t)((int32_t)X % (int32_t)Y); default: return X % Y; }
}
void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(TV(1), DP(1), F_RAD);                                  /* read-only: store fault */
    W32(DP(1)) = 0x600d600du; sfence_all();
    uint32_t bad = TV(3), ro = TV(1);                             /* TV(3): V=0 */
    for (int gap = 0; gap < 2; gap++) for (int op = 0; op < 5; op++) {
        uint32_t pc = 0, q = 0x55, l = 0x77, c = 10;
        tl_clear();
        if (gap == 0) switch (op) { case 0: LD_OP("mul", ""); break; case 1: LD_OP("div", ""); break; case 2: LD_OP("divu", ""); break;
                                    case 3: LD_OP("rem", ""); break; default: LD_OP("remu", ""); }
        else          switch (op) { case 0: LD_OP("mul", "nop\n"); break; case 1: LD_OP("div", "nop\n"); break; case 2: LD_OP("divu", "nop\n"); break;
                                    case 3: LD_OP("rem", "nop\n"); break; default: LD_OP("remu", "nop\n"); }
        CHECK(tl_n == 1 && tl_log[0].cause == 13 && tl_log[0].tval == bad && tl_log[0].epc == pc);
        CHECK(q == expect_of(op) && l == 0x77 && c == 11);
        pc = 0; q = 0x55; c = 10; tl_clear();
        if (gap == 0) switch (op) { case 0: ST_OP("mul", ""); break; case 1: ST_OP("div", ""); break; case 2: ST_OP("divu", ""); break;
                                    case 3: ST_OP("rem", ""); break; default: ST_OP("remu", ""); }
        else          switch (op) { case 0: ST_OP("mul", "nop\n"); break; case 1: ST_OP("div", "nop\n"); break; case 2: ST_OP("divu", "nop\n"); break;
                                    case 3: ST_OP("rem", "nop\n"); break; default: ST_OP("remu", "nop\n"); }
        CHECK(tl_n == 1 && tl_log[0].cause == 15 && tl_log[0].tval == ro && tl_log[0].epc == pc);
        CHECK(q == expect_of(op) && c == 11 && W32(DP(1)) == 0x600d600du);
    }
    T_DONE("t_dfault_after_muldiv");
}
// SPDX-License-Identifier: Apache-2.0
