/* B10b: shared helpers for the directed Sv32 tests (original code). */
#ifndef TL_H
#define TL_H
#include "mmu.h"

#define SSTATUS_SUM (1u << 18)
#define SSTATUS_MXR (1u << 19)
#define SSTATUS_SPP (1u << 8)
#define F_RWAD   (PTE_R | PTE_W | PTE_A | PTE_D)
#define F_RAD    (PTE_R | PTE_A | PTE_D)
#define F_XAD    (PTE_X | PTE_A | PTE_D)
#define F_RXAD   (PTE_R | PTE_X | PTE_A | PTE_D)
#define PTE_FLAGS(r, w, x, u) (((r) ? PTE_R : 0) | ((w) ? PTE_W : 0) | ((x) ? PTE_X : 0) | ((u) ? PTE_U : 0) | PTE_A | PTE_D)

extern uint32_t __demand_pool[];
#define DP(i)   ((uint32_t)__demand_pool + 4096u * (i))      /* physical page i of the pool (identity mapped, uncleared) */
#define W32(a)  (*(volatile uint32_t *)(a))
#define TV(i)   (0x10000000u + 0x1000u * (i))                /* generic 4 KiB test VAs (one L0 table) */
#define SV(i)   (0x20000000u + 0x400000u * (i))              /* generic 4 MiB test VAs */
#define CV      0x50000000u                                  /* code window (pg_* pages are mapped here) */
#define UV      0x30000000u                                  /* U-mode stub page window */
#define MDATA_VA 0x10010000u                                 /* data page loaded by pg_m1 */

/* pass/fail bookkeeping: CHECK records the first failing source line in tl_ff (x30 on exit when failing) */
extern uint32_t tl_ok, tl_ff;
#define CHECK(c) do { if (!(c)) { tl_ok = 0; if (!tl_ff) tl_ff = __LINE__; } } while (0)
void tl_done(const char *name) __attribute__((noreturn));
#define T_DONE(name) tl_done(name)
#ifdef RTL_ONLY
#define CHECK_RTL(c) CHECK(c)            /* checks only the RTL can satisfy (Spike flushes its whole TLB on every sfence/satp write) */
#define RTL_BLOCK(...) do { __VA_ARGS__ } while (0)
#else
#define CHECK_RTL(c) do { } while (0)
#define RTL_BLOCK(...) do { } while (0)
#endif

/* trap log filled by tl_trap (installed by tl_init) */
struct tl_rec { uint32_t cause, tval, epc, spp; };
extern volatile struct tl_rec tl_log[24];
extern volatile uint32_t tl_n;                /* traps logged since tl_clear() */
extern volatile uint32_t tl_nfault;           /* of those, page faults (12/13/15) */
extern uint32_t u_cause, u_tval, u_epc;       /* what ended the last run_u: 8 = its ecall, 12/13/15 = fault */
#define TL_SKIP  0xffffffffu                  /* resume at sepc+4 */
#define TL_RETRY 0xfffffffeu                  /* resume at sepc */
#define TL_RA    0xfffffffdu                  /* resume at the ra saved by the trap entry (ifetch fault after a call) */
extern uint32_t (*tl_fix)(uint32_t cause, uint32_t tval, uint32_t epc);   /* returns the resume pc or a TL_* code */
void tl_init(void);                           /* result bookkeeping, trap hook, clears log; paging state untouched */
void tl_clear(void);
void tl_setup(void);                          /* tl_init + pt_init + identity superpage (paging NOT enabled yet) */

uint32_t callv(uint32_t va, uint32_t a0, uint32_t a1);          /* S: jump to va with a0/a1, returns a0 (ra-based) */
uint32_t run_u(uint32_t uva, uint32_t a0, uint32_t a1);         /* U: sret to uva (SPP=0); returns a0 at the ecall/fault, cause in u_cause */
void     map_ucode(void);                                       /* UV -> u_page, U|R|X|A */
#define U_NOP (UV + 0x00)
#define U_LD  (UV + 0x10)
#define U_ST  (UV + 0x20)
#define U_JR  (UV + 0x30)
extern char pg_a[], pg_b[], pg_c[], pg_d[], pg_s0[], pg_s1[], pg_m0[], pg_m1[], u_page[];

/* M-mode service (MPRV): mprv_ld/mprv_st run one access in M with MPRV=1 and the given MPP (0 U, 1 S, 3 M) */
uint32_t mprv_ld(uint32_t va, uint32_t mpp, uint32_t *cause, uint32_t *tval);
void     mprv_st(uint32_t va, uint32_t mpp, uint32_t val, uint32_t *cause, uint32_t *tval);

static inline void csr_sstatus_set(uint32_t m)   { __asm__ volatile("csrs sstatus, %0" :: "r"(m) : "memory"); }
static inline void csr_sstatus_clr(uint32_t m)   { __asm__ volatile("csrc sstatus, %0" :: "r"(m) : "memory"); }
static inline void csr_satp_w(uint32_t v)        { __asm__ volatile("csrw satp, %0" :: "r"(v) : "memory"); }
static inline uint32_t csr_satp_r(void)          { uint32_t v; __asm__ volatile("csrr %0, satp" : "=r"(v)); return v; }
static inline void sfence_asid(uint32_t asid)    { __asm__ volatile("sfence.vma zero, %0" :: "r"(asid) : "memory"); }
static inline void sfence_va_asid(uint32_t va, uint32_t asid) { __asm__ volatile("sfence.vma %0, %1" :: "r"(va), "r"(asid) : "memory"); }

/* single faulting-capable accesses, with the PC of the access captured so tests can check sepc */
#define LD_AT(V_, A_, P_)  __asm__ volatile("la %[p], 1f\n1: lw %[v], 0(%[a])" : [v] "+r"(V_), [p] "=&r"(P_) : [a] "r"(A_) : "memory")
#define ST_AT(X_, A_, P_)  __asm__ volatile("la %[p], 1f\n1: sw %[x], 0(%[a])" : [p] "=&r"(P_) : [x] "r"(X_), [a] "r"(A_) : "memory")

/* expected-outcome model (spec rules, SUM/MXR dynamic): acc 0 load, 1 store, 2 fetch; mode 0 U, 1 S; f = PTE flags (A and D set) */
static inline int tl_allowed(int acc, int mode, uint32_t f, int sum, int mxr) {
    int r = !!(f & PTE_R), w = !!(f & PTE_W), x = !!(f & PTE_X), u = !!(f & PTE_U);
    if (!r && w) return 0;                         /* reserved encoding */
    if (!r && !w && !x) return 0;                  /* pointer PTE at level 0 */
    if (mode == 0 && !u) return 0;
    if (mode == 1 && u && (acc == 2 || !sum)) return 0;
    return acc == 0 ? (r || (mxr && x)) : acc == 1 ? w : x;
}
int      perm_sweep(int acc, int mode, int sum, int mxr);        /* 16 R/W/X/U combos vs tl_allowed; returns mismatches; needs map_ucode + paging on */
void     build_identity_4k(void);                                /* identity-map the 128 KiB RAM with 4 KiB RWX|A|D pages instead of the superpage */
extern uint32_t __s_trap_stack_top[];
#define tl_frame(i) (((volatile uint32_t *)((uint32_t)__s_trap_stack_top - 64))[i])   /* trap frame: 0 ra 1 t0 2 t1 3 t2 4 a0 5 a1 .. 11 a7 */
/* B10b batch 2 helpers */
#define PTE_OF(pa, fl) (((((uint32_t)(pa)) >> 12) << 10) | (fl))
extern uint32_t pr_val, pr_pc;
/* probe(acc, va): one S-mode access (0 load, 1 store of 0x5a5a0000^va, 2 fetch+return via callv) with the page-fault outcome:
 * returns 0 when no page fault, else the cause (12/13/15); 0xffff00cc if the fault's stval/sepc were wrong (cc = cause).
 * pr_val = loaded value (0xdead0000 when faulted) or the a0 the called code returned. */
uint32_t probe(int acc, uint32_t va);
uint32_t callv2(uint32_t va, uint32_t x0, uint32_t x1, uint32_t *o1);   /* like callv, also returns a1 */
extern uint32_t snap[12];
void snap_frame(void);                                                 /* copy the S trap frame (ra,t0..t2,a0..a7) into snap[] */
#define SNAP_A(n) snap[4 + (n)]                                        /* saved a<n> at trap time */
#endif
// SPDX-License-Identifier: Apache-2.0
