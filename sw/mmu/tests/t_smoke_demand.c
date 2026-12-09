/* Smoke 3: store page fault on an unmapped VA -> default handler maps a pool page and retries; then a load fault. */
#include "../mmu.h"
void s_main(void) {
    pt_init(); build_identity_map(); enable_paging(1);
    int ok = 1;
    volatile uint32_t *p = (volatile uint32_t *)0x40000010u;
    *p = 0x1234abcdu;                                          /* cause 15, handler maps, retry */
    ok = ok && trap_count == 1 && last_scause == CAUSE_SPF && last_stval == 0x40000010u;
    ok = ok && *p == 0x1234abcdu && trap_count == 1;           /* now a plain TLB hit */
    volatile uint32_t *q = (volatile uint32_t *)0x40003000u;
    uint32_t v = *q;                                           /* cause 13 on a fresh page; pool page reads 0 */
    ok = ok && trap_count == 2 && last_scause == CAUSE_LPF && last_stval == 0x40003000u && v == 0;
    *q = 7;
    ok = ok && *q == 7 && trap_count == 2;
    test_done("t_smoke_demand", ok);
}
// SPDX-License-Identifier: Apache-2.0
