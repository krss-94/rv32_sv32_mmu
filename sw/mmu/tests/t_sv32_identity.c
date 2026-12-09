/* Identity superpage: paging on, code/data/stack keep working, VA == PA, no trap. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    CHECK((csr_satp_r() >> 31) == 1 && (csr_satp_r() & 0x3fffffu) == (root_pa() >> 12));
    for (uint32_t i = 0; i < 6; i++) W32(DP(i)) = 0x1000u + i;
    for (uint32_t i = 0; i < 6; i++) CHECK(W32(DP(i)) == 0x1000u + i);
    volatile uint32_t buf[32];                                  /* the C stack lives in the translated region */
    for (uint32_t i = 0; i < 32; i++) buf[i] = i * 3u;
    uint32_t s = 0; for (uint32_t i = 0; i < 32; i++) s += buf[i];
    CHECK(s == 3u * 496u);
    CHECK(callv((uint32_t)pg_a, 0, 0) == 0xA);                  /* fetch from another identity page */
    CHECK(tl_nfault == 0);
    T_DONE("t_sv32_identity");
}
// SPDX-License-Identifier: Apache-2.0
