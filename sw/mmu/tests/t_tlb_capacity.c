/* Working sets larger than the DTLB/ITLB (8 data pages, 4 code pages): every access returns the right data/code, no spurious fault, in
 * sequential, strided and reverse order; RTL only: an entry evicted by 6 newer fills is re-walked, so a PTE edited without sfence is seen. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    for (uint32_t i = 0; i < 8; i++) { map_4k(TV(i), DP(i), F_RWAD); W32(DP(i)) = 0x3000u + i; W32(DP(i) + 0x7fc) = 0x4000u + i; }
    char *cp[4] = { pg_a, pg_b, pg_c, pg_d };
    for (uint32_t i = 0; i < 4; i++) map_4k(CV + 0x1000u * i, (uint32_t)cp[i], F_RXAD);
    sfence_all(); tl_clear();
    for (int r = 0; r < 4; r++) {
        for (uint32_t i = 0; i < 8; i++) CHECK(W32(TV(i)) == 0x3000u + i);
        for (uint32_t i = 8; i-- > 0;)   CHECK(W32(TV(i) + 0x7fc) == 0x4000u + i);
        for (uint32_t i = 0; i < 8; i++) { uint32_t j = (i * 3u) & 7u; W32(TV(j) + 0x10) = 0x5000u + j; }
        for (uint32_t i = 0; i < 8; i++) CHECK(W32(DP(i) + 0x10) == 0x5000u + i);
        for (uint32_t i = 0; i < 12; i++) CHECK(callv(CV + 0x1000u * ((i * 3u) & 3u), 0, 0) == 0xA + ((i * 3u) & 3u));
        if (r == 1) sfence_all();
    }
    CHECK(tl_nfault == 0);
    (void)W32(TV(0)); W32(DP(0)) = 0x6001; W32(DP(5)) = 0x6005;   /* RTL only: TV(0) cached, then 6 newer fills evict it */
    for (uint32_t i = 1; i <= 6; i++) (void)W32(TV(i));
    *pte_l0(TV(0)) = PTE_OF(DP(5), PTE_V | F_RWAD);                /* no sfence: the old entry must be gone, the walk sees the new PTE */
    CHECK_RTL(W32(TV(0)) == 0x6005);
    sfence_all(); CHECK(W32(TV(0)) == 0x6005);
    T_DONE("t_tlb_capacity");
}
// SPDX-License-Identifier: Apache-2.0
