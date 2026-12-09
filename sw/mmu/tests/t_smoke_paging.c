/* Smoke 2: identity map + paging on; a 4 KiB mapping and a 4 MiB superpage alias both translate. */
#include "../mmu.h"
extern uint32_t __demand_pool[];
static const volatile uint32_t magic = 0x13572468u;           /* .rodata word read through a superpage alias */
void s_main(void) {
    pt_init(); build_identity_map(); enable_paging(1);
    int ok = 1;
    uint32_t pa = (uint32_t)__demand_pool;
    ok = ok && map_4k(0x10000000u, pa, PTE_R | PTE_W | PTE_A | PTE_D) == 0;
    sfence_va(0x10000000u);
    *(volatile uint32_t *)0x10000000u = 0xcafe0001u;
    ok = ok && *(volatile uint32_t *)pa == 0xcafe0001u;        /* store via VA seen at the PA */
    *(volatile uint32_t *)(pa + 4) = 0xcafe0002u;
    ok = ok && *(volatile uint32_t *)0x10000004u == 0xcafe0002u; /* store via PA seen via VA */
    ok = ok && map_4m(0x20000000u, RAM_BASE, PTE_R | PTE_A) == 0; /* read-only 4 MiB alias of RAM */
    sfence_all();
    ok = ok && *(const volatile uint32_t *)(0x20000000u + ((uint32_t)&magic - RAM_BASE)) == 0x13572468u;
    ok = ok && trap_count == 0;
    test_done("t_smoke_paging", ok);
}
// SPDX-License-Identifier: Apache-2.0
