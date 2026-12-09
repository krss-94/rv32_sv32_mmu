/* stval is the full faulting virtual address (page offset included, base+immediate resolved, negative immediates, an access that leaves a
 * mapped page into an unmapped one), for every load/store width, and for fetches at word-aligned offsets. sepc is the faulting instruction. */
#include "../tl.h"
#define LDX(I, VA_) do { uint32_t va_ = (VA_), g_ = 0xdead0000u, p_ = 0; tl_clear(); \
    __asm__ volatile("la %[p],1f\n1: " I " %[v],0(%[a])" : [v] "+r"(g_), [p] "=&r"(p_) : [a] "r"(va_) : "memory"); \
    CHECK(tl_n == 1 && tl_log[0].cause == 13 && tl_log[0].tval == va_ && tl_log[0].epc == p_ && g_ == 0xdead0000u); } while (0)
#define STX(I, VA_) do { uint32_t va_ = (VA_), p_ = 0; tl_clear(); \
    __asm__ volatile("la %[p],1f\n1: " I " %[x],0(%[a])" : [p] "=&r"(p_) : [x] "r"(0x5au), [a] "r"(va_) : "memory"); \
    CHECK(tl_n == 1 && tl_log[0].cause == 15 && tl_log[0].tval == va_ && tl_log[0].epc == p_); } while (0)
void s_main(void) {
    tl_setup(); enable_paging(1);
    map_4k(TV(0), DP(0), F_RWAD); sfence_all();                       /* TV(0) mapped; TV(1), TV(4), TV(5) are V=0 */
    static const uint32_t offs[] = { 0, 1, 2, 3, 4, 5, 0x3a7, 0x555, 0x7ff, 0x800, 0x801, 0xaaa, 0xffc, 0xffd, 0xffe, 0xfff };
    for (uint32_t k = 0; k < sizeof offs / sizeof offs[0]; k++) {
        uint32_t o = offs[k], va = TV(4) + o;
        LDX("lb", va); LDX("lbu", va); LDX("lh", va & ~1u); LDX("lhu", va & ~1u); LDX("lw", va & ~3u);
        STX("sb", va); STX("sh", va & ~1u); STX("sw", va & ~3u);
        CHECK(probe(2, CV + (o & ~3u)) == 12);                        /* fetch: tval == epc == target (probe checks both) */
    }
    uint32_t g = 0xdead0000u, p = 0, b = TV(5) + 0x7f0u;              /* base + positive immediate */
    tl_clear();
    __asm__ volatile("la %[p],1f\n1: lw %[v],0x10(%[a])" : [v] "+r"(g), [p] "=&r"(p) : [a] "r"(b) : "memory");
    CHECK(tl_log[0].tval == b + 0x10u && tl_log[0].epc == p && tl_n == 1);
    b = TV(5) + 8u; tl_clear();                                       /* negative immediate */
    __asm__ volatile("la %[p],1f\n1: lw %[v],-8(%[a])" : [v] "+r"(g), [p] "=&r"(p) : [a] "r"(b) : "memory");
    CHECK(tl_log[0].tval == TV(5) && tl_log[0].epc == p && tl_n == 1);
    b = TV(0) + 0xff8u; tl_clear();                                   /* mapped base, immediate crosses into unmapped TV(1) */
    __asm__ volatile("la %[p],1f\n1: lw %[v],8(%[a])" : [v] "+r"(g), [p] "=&r"(p) : [a] "r"(b) : "memory");
    CHECK(tl_log[0].tval == TV(1) && tl_log[0].epc == p && tl_n == 1);
    b = TV(0) + 0xff8u; tl_clear();
    __asm__ volatile("la %[p],1f\n1: sw %[x],4(%[a])" : [p] "=&r"(p) : [x] "r"(0x5au), [a] "r"(b) : "memory");
    CHECK(tl_n == 0);                                                 /* TV(0)+0xffc is still inside the mapped page */
    T_DONE("t_stval_offsets");
}
// SPDX-License-Identifier: Apache-2.0
