/* Svade for fetch: A=0 on an executable leaf -> instruction page fault (12); D is not needed for fetch. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); map_ucode(); enable_paging(1);
    map_4k(CV, (uint32_t)pg_a, PTE_X);                          /* A=0 */
    map_4k(CV + 0x1000, (uint32_t)pg_b, PTE_X | PTE_A);         /* A=1, D=0: fetch OK */
    map_4k(CV + 0x2000, (uint32_t)pg_c, PTE_U | PTE_X);         /* U page, A=0 */
    sfence_all();
    CHECK(probe(2, CV) == 12);
    CHECK(*pte_l0(CV) == PTE_OF(pg_a, PTE_X | PTE_V));
    CHECK(probe(2, CV + 0x1000) == 0 && pr_val == 0xB);
    run_u(CV + 0x2000, 0, 0);
    CHECK(u_cause == 12 && u_tval == CV + 0x2000 && u_epc == CV + 0x2000);
    *pte_l0(CV) |= PTE_A;
    CHECK(probe(2, CV) == 0 && pr_val == 0xA);
    *pte_l0(CV + 0x2000) |= PTE_A;
    run_u(CV + 0x2000, 0, 0);
    CHECK(u_cause == 8);
    T_DONE("t_ad_fault_fetch");
}
// SPDX-License-Identifier: Apache-2.0
