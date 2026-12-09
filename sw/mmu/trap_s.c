/* B10a: S-mode trap handler in C. Default behaviour: demand-map data page faults inside [DEMAND_BASE, DEMAND_END) and retry. */
#include "mmu.h"
extern uint32_t __demand_pool[], __demand_pool_end[];
volatile uint32_t trap_count, last_scause, last_stval, last_sepc;
uint32_t (*s_trap_hook)(uint32_t, uint32_t, uint32_t);
static uint32_t next_page;

uint32_t s_trap_c(uint32_t scause, uint32_t stval, uint32_t sepc) {
    trap_count++; last_scause = scause; last_stval = stval; last_sepc = sepc;
    if (s_trap_hook) return s_trap_hook(scause, stval, sepc);
    if ((scause == CAUSE_LPF || scause == CAUSE_SPF) && stval >= DEMAND_BASE && stval < DEMAND_END) {
        uint32_t pa = (uint32_t)__demand_pool + 4096u * next_page;
        if (pa + 4096u > (uint32_t)__demand_pool_end) fail(scause, stval, sepc);
        next_page++;
        if (map_4k(stval & ~0xfffu, pa, PTE_R | PTE_W | PTE_A | PTE_D) != 0) fail(scause, stval, sepc);
        sfence_va(stval);
        return sepc;                                           /* retry the faulting instruction */
    }
    fail(scause, stval, sepc);
}
// SPDX-License-Identifier: Apache-2.0
