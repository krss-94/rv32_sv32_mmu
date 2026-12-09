/* A faulting instruction has no architectural effect: at trap time every GPR still holds its pre-instruction value (including rd of a faulting
 * load, and the base register when rd == base), memory is untouched for faulting stores, and a faulting jalr target leaves ra = link value. */
#include "../tl.h"
static uint32_t sn[12];
static uint32_t fix_s(uint32_t c, uint32_t tv, uint32_t epc) { (void)tv; (void)epc; snap_frame(); for (int i = 0; i < 12; i++) sn[i] = snap[i]; return c == 12 ? TL_RA : TL_SKIP; }
#define PRE "li a0,0xA000\n li a1,0xA111\n li a2,0xA222\n li a3,0xA333\n li a4,0xA444\n li a5,0xA555\n li a6,0xA666\n li a7,0xA777\n li t1,0x2121\n li t2,0x2222\n mv t0,%[a]\n la %[p],1f\n"
#define NOSE(INSN) __asm__ volatile("mv %[r], ra\n" PRE "1: " INSN : [r] "=&r"(rr), [p] "=&r"(pc) : [a] "r"(va) \
    : "a0","a1","a2","a3","a4","a5","a6","a7","t0","t1","t2","memory")
static void frame_ok(uint32_t rr, int a5_changes, uint32_t t0exp) {
    CHECK(sn[0] == rr && sn[1] == t0exp && sn[2] == 0x2121 && sn[3] == 0x2222);
    for (int i = 0; i < 8; i++) { if (i == 5 && a5_changes) continue; CHECK(sn[4 + i] == 0xA000u + 0x111u * i); }
}
void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(TV(1), DP(1), F_RAD);                                  /* RO page; TV(3) is V=0 */
    W32(DP(1)) = 0x600d600du; W32(DP(1) + 4) = 0x0badcafeu; sfence_all();
    tl_fix = fix_s;
    uint32_t va = TV(3), rr, pc;
    NOSE("lb  a5, 0(t0)"); CHECK(tl_nfault == 1 && tl_log[0].tval == va); frame_ok(rr, 0, va); tl_clear();
    NOSE("lbu a5, 1(t0)"); frame_ok(rr, 0, va); tl_clear();
    NOSE("lh  a5, 2(t0)"); frame_ok(rr, 0, va); tl_clear();
    NOSE("lhu a5, 2(t0)"); frame_ok(rr, 0, va); tl_clear();
    NOSE("lw  a5, 4(t0)"); frame_ok(rr, 0, va); tl_clear();
    NOSE("lw  t0, 0(t0)"); CHECK(sn[1] == va); CHECK(sn[0] == rr && sn[2] == 0x2121 && sn[3] == 0x2222);
    tl_clear(); va = TV(1);                                       /* stores to the RO page: registers intact, memory untouched */
    NOSE("sb  a5, 0(t0)"); CHECK(tl_nfault == 1 && tl_log[0].cause == 15 && tl_log[0].tval == va); frame_ok(rr, 0, va); tl_clear();
    NOSE("sh  a5, 2(t0)"); frame_ok(rr, 0, va); tl_clear();
    NOSE("sw  a5, 4(t0)"); frame_ok(rr, 0, va); tl_clear();
    CHECK(W32(DP(1)) == 0x600d600du && W32(DP(1) + 4) == 0x0badcafeu);
    va = CV;                                                       /* fetch fault after jalr: ra holds the link address (label 2) */
    uint32_t lk = 0;
    __asm__ volatile("mv %[r], ra\n" PRE "1: la %[k], 2f\n jalr ra, 0(t0)\n 2: nop"
                     : [r] "=&r"(rr), [p] "=&r"(pc), [k] "=&r"(lk) : [a] "r"(va) : "ra","a0","a1","a2","a3","a4","a5","a6","a7","t0","t1","t2","memory");
    CHECK(tl_nfault == 1 && tl_log[0].cause == 12 && tl_log[0].tval == CV && tl_log[0].epc == CV);
    CHECK(sn[0] == lk);                                           /* jalr itself retired: ra = pc+4 */
    T_DONE("t_fault_no_side_effects");
}
// SPDX-License-Identifier: Apache-2.0
