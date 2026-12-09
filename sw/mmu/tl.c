/* B10b: shared test runtime: trap recording hook, U-mode runner, M-service wrappers. */
#include "tl.h"
uint32_t tl_ok, tl_ff;
volatile struct tl_rec tl_log[24];
volatile uint32_t tl_n, tl_nfault;
uint32_t u_cause, u_tval, u_epc;
uint32_t (*tl_fix)(uint32_t, uint32_t, uint32_t);
extern uint32_t u_ret_pc;

void tl_clear(void) { tl_n = 0; tl_nfault = 0; trap_count = 0; }

static uint32_t tl_trap(uint32_t cause, uint32_t tval, uint32_t epc) {
    uint32_t ss; __asm__ volatile("csrr %0, sstatus" : "=r"(ss));
    uint32_t spp = (ss >> 8) & 1;
    if (tl_n < 24) { tl_log[tl_n].cause = cause; tl_log[tl_n].tval = tval; tl_log[tl_n].epc = epc; tl_log[tl_n].spp = spp; }
    tl_n++;
    if (cause == 12 || cause == 13 || cause == 15) tl_nfault++;
    if (!spp) {                                  /* trap from U: end the U run, return to S at run_u's continuation */
        u_cause = cause; u_tval = tval; u_epc = epc;
        csr_sstatus_set(SSTATUS_SPP);
        return u_ret_pc;
    }
    uint32_t r = TL_SKIP;
    if (tl_fix) r = tl_fix(cause, tval, epc);
    else if (cause == 12) r = TL_RA;
    if (r == TL_SKIP)  return epc + 4;
    if (r == TL_RETRY) return epc;
    if (r == TL_RA)    return ((uint32_t *)((uint32_t)__s_trap_stack_top - 64))[0];   /* ra slot of the trap frame */
    return r;
}

void tl_init(void) { tl_ok = 1; tl_ff = 0; tl_fix = 0; tl_clear(); u_cause = 0; s_trap_hook = tl_trap; }
void tl_setup(void) { tl_init(); pt_init(); build_identity_map(); }
void tl_done(const char *name) {
    if (!tl_ok) __asm__ volatile("mv x30, %0" :: "r"(tl_ff) : "t5");
    test_done(name, tl_ok);
}
void map_ucode(void) { map_4k(UV, (uint32_t)u_page, PTE_U | PTE_R | PTE_X | PTE_A); }

uint32_t mprv_ld(uint32_t va, uint32_t mpp, uint32_t *cause, uint32_t *tval) {
    register uint32_t r0 __asm__("a0") = 1, r1 __asm__("a1") = va, r2 __asm__("a2") = mpp, r3 __asm__("a3") = 0;
    __asm__ volatile("mret" : "+r"(r0), "+r"(r1), "+r"(r2) : "r"(r3) : "memory");
    *cause = r1; *tval = r2; return r0;
}
void mprv_st(uint32_t va, uint32_t mpp, uint32_t val, uint32_t *cause, uint32_t *tval) {
    register uint32_t r0 __asm__("a0") = 2, r1 __asm__("a1") = va, r2 __asm__("a2") = mpp, r3 __asm__("a3") = val;
    __asm__ volatile("mret" : "+r"(r0), "+r"(r1), "+r"(r2) : "r"(r3) : "memory");
    *cause = r1; *tval = r2;
}

void build_identity_4k(void) {
    for (uint32_t pa = RAM_BASE; pa < RAM_BASE + 0x20000u; pa += 4096u) map_4k(pa, pa, PTE_RWXAD);
}

/* Sweep all 16 (R,W,X,U) leaf combinations for one access type and mode against the spec model. Each combination maps one
 * VA, performs one access and checks: outcome (fault or not), the fault cause/tval/epc, and that a faulting access has no
 * architectural effect (rd unchanged / memory unchanged / no code run). */
int perm_sweep(int acc, int mode, int sum, int mxr) {
    int bad = 0;
    csr_sstatus_clr(SSTATUS_SUM | SSTATUS_MXR);
    if (sum) csr_sstatus_set(SSTATUS_SUM);
    if (mxr) csr_sstatus_set(SSTATUS_MXR);
    static const uint32_t cause_of[3] = {13, 15, 12};
    uint32_t va = acc == 2 ? CV : TV(0);
    for (uint32_t m = 0; m < 16; m++) {
        uint32_t f = PTE_FLAGS(m & 1, (m >> 1) & 1, (m >> 2) & 1, (m >> 3) & 1), pc = 0, got = 0, ret = 0;
        int ok_exp = tl_allowed(acc, mode, f, sum, mxr);
        W32(DP(0)) = 0x11110000u + m;
        map_4k(va, acc == 2 ? (uint32_t)pg_a : DP(0), f);
        sfence_va(va);
        tl_clear();
        if (mode == 1) {
            if (acc == 0)      { got = 0xdead0000u; LD_AT(got, va, pc); }
            else if (acc == 1) { ST_AT(0x22220000u + m, va, pc); }
            else               { ret = callv(va, 0, 0); pc = va; }
        } else {
            if (acc == 0)      { got = run_u(U_LD, va, 0); pc = UV + 0x10; }
            else if (acc == 1) { run_u(U_ST, va, 0x22220000u + m); pc = UV + 0x20; }
            else               { ret = run_u(va, 0, 0); pc = va; }
        }
        int fl = tl_nfault, e = 1;
        if (ok_exp) {
            e = (fl == 0) &&
                (acc == 0 ? (mode == 1 ? got : got) == 0x11110000u + m :
                 acc == 1 ? W32(DP(0)) == 0x22220000u + m : ret == 0xA);
            if (mode == 0) e = e && u_cause == 8;
        } else {
            uint32_t c = 0, tv = 0, ep = 0;
            for (uint32_t i = 0; i < tl_n && i < 24; i++) if (tl_log[i].cause == cause_of[acc]) { c = tl_log[i].cause; tv = tl_log[i].tval; ep = tl_log[i].epc; }
            e = (fl == 1) && c == cause_of[acc] && tv == va && ep == pc &&
                (acc == 0 ? (mode == 1 ? got == 0xdead0000u : got == va) :   /* rd unchanged (U stub: a0 still holds the address) */
                 acc == 1 ? W32(DP(0)) == 0x11110000u + m : ret != 0xA);
            if (mode == 0) e = e && u_cause == cause_of[acc];
        }
        if (!e) { bad++; if (!tl_ff) tl_ff = 1000 + m; tl_ok = 0; }
    }
    csr_sstatus_clr(SSTATUS_SUM | SSTATUS_MXR);
    return bad;
}

uint32_t pr_val, pr_pc, snap[12];
void snap_frame(void) { for (int i = 0; i < 12; i++) snap[i] = tl_frame(i); }
uint32_t probe(int acc, uint32_t va) {
    uint32_t pc = 0, got = 0xdead0000u;
    tl_clear();
    if (acc == 0)      { LD_AT(got, va, pc); }
    else if (acc == 1) { ST_AT(0x5a5a0000u ^ va, va, pc); got = 0xdead0000u; }
    else               { got = callv(va, 0, 0); pc = va; }
    pr_val = got; pr_pc = pc;
    if (!tl_nfault) return 0;
    uint32_t c = tl_log[0].cause;
    if (tl_log[0].tval != va || tl_log[0].epc != pc) return 0xffff0000u | c;
    return c;
}
uint32_t callv2(uint32_t va, uint32_t x0, uint32_t x1, uint32_t *o1) {
    register uint32_t a0 __asm__("a0") = x0, a1 __asm__("a1") = x1;
    __asm__ volatile("jalr %[t]" : "+r"(a0), "+r"(a1) : [t] "r"(va)
                     : "ra", "t0", "t1", "t2", "a2", "a3", "a4", "a5", "a6", "a7", "t3", "t4", "t5", "t6", "memory");
    if (o1) *o1 = a1;
    return a0;
}
// SPDX-License-Identifier: Apache-2.0
