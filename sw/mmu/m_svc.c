/* B10b: M-mode service routines (called from m_trap in crt0_mmu.S when S executes `mret`, which is illegal in S).
 * Purpose: run loads/stores with mstatus.MPRV=1 so the tests can check MPRV/MPP translation and permissions.
 * ops: 1 = MPRV load  (a = VA, b = MPP: 0 U, 1 S, 3 M)       -> a0 = value (0xdead0000 if the access faulted)
 *      2 = MPRV store (a = VA, b = MPP, c = value)           -> a0 = 0
 * a1 = mcause of a faulting access or 0xffffffff, a2 = mtval of it (set via m_res_cause / m_res_tval).
 * The access is one instruction in a single asm block; a fault is taken by m_nested in crt0 (M-to-M trap), which records
 * cause/tval, skips the instruction and returns here; the block then clears MPRV. */
#include "mmu.h"
volatile uint32_t m_res_cause, m_res_tval, m_in_svc;
uint32_t m_svc_c(uint32_t op, uint32_t a, uint32_t b, uint32_t c) {
    uint32_t v = 0xdead0000u, mpp = (b & 3u) << 11;
    m_res_cause = 0xffffffffu; m_res_tval = 0; m_in_svc = 1;
    if (op == 1) {
        __asm__ volatile("li t0, 0x1800\n\tcsrc mstatus, t0\n\tcsrs mstatus, %[m]\n\tli t0, 0x20000\n\tcsrs mstatus, t0\n\t"
                         "lw %[v], 0(%[a])\n\tli t0, 0x20000\n\tcsrc mstatus, t0"
                         : [v] "+r"(v) : [a] "r"(a), [m] "r"(mpp) : "t0", "memory");
    } else if (op == 2) {
        v = 0;
        __asm__ volatile("li t0, 0x1800\n\tcsrc mstatus, t0\n\tcsrs mstatus, %[m]\n\tli t0, 0x20000\n\tcsrs mstatus, t0\n\t"
                         "sw %[c], 0(%[a])\n\tli t0, 0x20000\n\tcsrc mstatus, t0"
                         : : [a] "r"(a), [m] "r"(mpp), [c] "r"(c) : "t0", "memory");
    }
    m_in_svc = 0;
    return v;
}
// SPDX-License-Identifier: Apache-2.0
