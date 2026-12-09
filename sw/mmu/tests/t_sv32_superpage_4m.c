/* 4 MiB superpages: offsets across the superpage, two VAs for the same superpage, read-only superpage. */
#include "../tl.h"
void s_main(void) {
    tl_setup();
    for (uint32_t i = 0; i < 8; i++) W32(DP(i)) = 0xC000u + 0x11u * i;
    map_4m(SV(0), RAM_BASE, F_RWAD); map_4m(SV(1), RAM_BASE, F_RWAD); map_4m(SV(2), RAM_BASE, F_RAD);
    enable_paging(1);
    for (uint32_t i = 0; i < 8; i++) {
        uint32_t off = DP(i) - RAM_BASE;
        CHECK(W32(SV(0) + off) == 0xC000u + 0x11u * i);
        CHECK(W32(SV(1) + off + 0) == 0xC000u + 0x11u * i);
        CHECK(W32(SV(2) + off) == 0xC000u + 0x11u * i);
    }
    W32(SV(0) + (DP(3) - RAM_BASE) + 4) = 0x5a5au;
    CHECK(W32(DP(3) + 4) == 0x5a5au && W32(SV(1) + (DP(3) - RAM_BASE) + 4) == 0x5a5au);
    CHECK(tl_n == 0);
    uint32_t pc = 0, x = 0x1234u;
    ST_AT(x, SV(2) + (DP(4) - RAM_BASE), pc);                   /* store to the read-only superpage */
    CHECK(tl_n == 1 && tl_log[0].cause == 15 && tl_log[0].tval == SV(2) + (DP(4) - RAM_BASE) && tl_log[0].epc == pc);
    CHECK(W32(DP(4)) == 0xC000u + 0x11u * 4);
    T_DONE("t_sv32_superpage_4m");
}
// SPDX-License-Identifier: Apache-2.0
