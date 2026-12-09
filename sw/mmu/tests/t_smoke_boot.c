/* Smoke 1: M-mode boot reached S-mode with paging off; stvec/sscratch/medeleg work: ecall from S traps to S (cause 9),
 * and the trap entry/exit preserves the interrupted sp and re-arms sscratch (a missing swap-back is otherwise invisible,
 * because the handler stack is valid memory too). */
#include "../mmu.h"
static uint32_t hook(uint32_t scause, uint32_t stval, uint32_t sepc) { (void)stval; return scause == CAUSE_ECALL_S ? sepc + 4 : sepc; }
void s_main(void) {
    uint32_t satp, sp0, sp1, ss0, ss1;
    __asm__ volatile("csrr %0, satp" : "=r"(satp));
    int ok = (satp == 0);                                      /* paging off, S-level CSR readable */
    s_trap_hook = hook;
    __asm__ volatile("mv %0, sp\n\tcsrr %1, sscratch" : "=r"(sp0), "=r"(ss0) :: "memory");
    __asm__ volatile("ecall" ::: "memory");                    /* delegated by medeleg bit 9 */
    __asm__ volatile("mv %0, sp\n\tcsrr %1, sscratch" : "=r"(sp1), "=r"(ss1) :: "memory");
    ok = ok && trap_count == 1 && last_scause == CAUSE_ECALL_S;
    ok = ok && sp1 == sp0 && ss1 == ss0 && sp0 != ss0;         /* sp preserved, sscratch re-armed, the two stacks differ */
    test_done("t_smoke_boot", ok);
}
// SPDX-License-Identifier: Apache-2.0
