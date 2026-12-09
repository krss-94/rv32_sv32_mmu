/* B11b: engine for the random page-table programs (tb/lockstep/rand_prog.py).
 * The generated program (assembly) builds its page tables through rp_map4/rp_map_super, mutates PTEs itself with plain
 * stores, and takes every page fault in rp_fix (installed as tl_fix): skip, demand-map, fix A/D (with or without sfence),
 * fix permissions, or toggle SUM/MXR, all decided by a seeded xorshift stream, so Spike and the RTL take the same decisions.
 * Rules the generator and this file keep (a violation shows up as a FALSE divergence, never as a missed bug):
 *  - every page-table change that can leave a stale cached copy is followed by an sfence.vma that covers it (the handler
 *    uses sfence.vma va,zero; the one exception is an A/D-only change without sfence, which relies on rule D4);
 *  - leaf PPNs point only into the demand pool or the pg_* code pages, so a random store can never hit code or tables;
 *  - pointer PTEs are written with flags = V only (Finding 1: U/A/D on a pointer PTE) unless the finding1 op is used. */
#include "rand_hw.h"

#define RP_MAX_TRAPS 300u
#define CODE_VA_BASE 0x50000000u
#define UV_REGION    UV
extern char pg_a[];                                   /* pg_a, pg_b, pg_c are contiguous 4 KiB pages (rand_stubs.S) */
extern uint32_t rp_seed;                              /* emitted by the generated program (.data) */
volatile uint32_t rp_root, rp_ntrap;
uint32_t rp_fix(uint32_t cause, uint32_t tval, uint32_t epc);
static uint32_t rng_s, last_c, last_v, last_e;
static struct { uint32_t vpn1, pte; } sv[2][6];
static int nsv[2];

static uint32_t rnd(void) { uint32_t x = rng_s; x ^= x << 13; x ^= x >> 17; x ^= x << 5; return rng_s = x; }
static uint32_t mkpte(uint32_t pa, uint32_t fl) { return ((pa >> 12) << 10) | fl; }
static uint32_t pa_of(uint32_t which, uint32_t k) { return which ? (uint32_t)pg_a + 4096u * (k % 3u) : DP(k & 7u); }
static int is_code(uint32_t va) { return (va >> 22) == (CODE_VA_BASE >> 22); }

void rp_share_l1(uint32_t va) { pt_use(0); uint32_t e = *pte_l1(va); pt_use(1); *pte_l1(va) = e; pt_use(0); }

void rp_setup(void) {
    static const uint16_t offs[] = {0x000, 0x004, 0x008, 0x00c, 0x010, 0x020, 0x040, 0x07c, 0x400, 0x7fc, 0x800, 0xff8, 0xffc};
    tl_setup();                                       /* tl_init + pt_init (root 0 selected) + identity superpage in root 0 */
    pt_use(1); build_identity_map(); pt_use(0);
    map_ucode(); rp_share_l1(UV_REGION);              /* U stub page: one L0 table shared by both roots, never mutated */
    for (uint32_t p = 0; p < 8; p++)                  /* only these word offsets are ever accessed: initialise exactly them */
        for (uint32_t i = 0; i < sizeof offs / sizeof offs[0]; i++)
            W32(DP(p) + offs[i]) = (p * 0x9e3779b1u) ^ (offs[i] * 0x85ebca6bu) ^ rp_seed;
    rng_s = rp_seed | 1u; nsv[0] = nsv[1] = 0; rp_root = 0; rp_ntrap = 0; last_c = 0;
    tl_fix = rp_fix;
}

int rp_map4(uint32_t root, uint32_t va, uint32_t which, uint32_t k, uint32_t fl) {
    pt_use(root); int r = map_4k(va, pa_of(which, k), fl); pt_use(0); return r;
}
int rp_map_super(uint32_t root, uint32_t va, uint32_t fl, uint32_t misal) {
    pt_use(root); uint32_t pa = RAM_BASE + (misal ? 0x1000u : 0u);       /* misaligned: PPN[0] != 0 -> page fault */
    uint32_t *e = pte_l1(va); *e = mkpte(pa, fl | PTE_V); pt_use(0); return 0;
}
uint32_t *rp_l0addr(uint32_t root, uint32_t va) { pt_use(root); return pte_l0(va); }   /* NULL unless L1 holds a pointer PTE */
uint32_t rp_switch(uint32_t root, uint32_t asid) { rp_root = root; return satp_of(root, asid); }

/* op 0 invalidate (pointer saved), 1 restore the saved pointer, 2 superpage leaf, 3 misaligned superpage,
 * 4 pointer with extra U/A/D bits (Finding 1 control: only emitted with --finding1). The caller follows with sfence.vma zero,zero. */
void rp_l1_op(uint32_t root, uint32_t va, uint32_t op, uint32_t fl) {
    pt_use(root);
    uint32_t *e = pte_l1(va), cur = *e, v1 = va >> 22;
    int i = 0; while (i < nsv[root] && sv[root][i].vpn1 != v1) i++;
    if ((cur & PTE_V) && !(cur & (PTE_R | PTE_W | PTE_X))) {                    /* currently a pointer: remember it */
        if (i == nsv[root] && nsv[root] < 6) { sv[root][i].vpn1 = v1; nsv[root]++; }
        if (i < nsv[root]) sv[root][i].pte = cur & ~(PTE_U | PTE_A | PTE_D);
    }
    if (op == 0) *e = 0;
    else if (op == 1) { if (i < nsv[root]) *e = sv[root][i].pte; }
    else if (op == 2 || op == 3) *e = mkpte(RAM_BASE + (op == 3 ? 0x1000u : 0u), (fl | PTE_V) & 0x3ffu);
    else if (op == 4) { if (i < nsv[root]) *e = sv[root][i].pte | (fl & (PTE_U | PTE_A | PTE_D)); }
    pt_use(0);
}

static uint32_t new_flags(uint32_t cause, uint32_t rr, int code) {
    uint32_t fl = PTE_R | PTE_A | ((rr & 1) ? 0 : PTE_D) | ((rr & 4) ? PTE_W : 0);
    if (code) fl |= PTE_X;
    if (cause == 15) fl |= PTE_W | PTE_R;
    if (rr & 8) fl |= PTE_U;                                                    /* sometimes a U page: S access then needs SUM */
    if ((fl & PTE_W) && !(fl & PTE_R)) fl |= PTE_R;
    return fl;
}

uint32_t rp_fix(uint32_t cause, uint32_t tval, uint32_t epc) {
    rp_ntrap++;
    if (cause != 12 && cause != 13 && cause != 15) return TL_SKIP;             /* ecall from the pg_* code pages */
    uint32_t dflt = cause == 12 ? TL_RA : TL_SKIP;
    if (rp_ntrap > RP_MAX_TRAPS) return dflt;
    if (cause == last_c && tval == last_v && epc == last_e) { last_c = 0; return dflt; }   /* the retry faulted again: give up */
    last_c = cause; last_v = tval; last_e = epc;
    uint32_t r = rnd();
    if ((r & 7) < 2) { last_c = 0; return dflt; }                               /* 25%: just skip */
    pt_use(rp_root);
    uint32_t va = tval, *e1 = pte_l1(va), p1 = *e1, *pp, pte, rr = r >> 3;
    if (!(p1 & PTE_V)) {                                                        /* invalid L1 entry: demand-map a 4 KiB page */
        int code = (cause == 12) || is_code(va);   /* B11c fix: any instruction-fetch fault must get a code page (seed 104 idx 13: S-region alias fetch got a data pool page and executed junk) */
        if (map_4k(va & ~0xfffu, pa_of(code, rnd()), new_flags(cause, rr, code)) != 0) { last_c = 0; return dflt; }
        rp_sfence_va(va); return TL_RETRY;
    }
    if (!(p1 & (PTE_R | PTE_W | PTE_X))) {                                      /* pointer PTE */
        if (p1 & (PTE_U | PTE_A | PTE_D)) { *e1 = p1 & ~(PTE_U | PTE_A | PTE_D); rp_sfence_va(va); return TL_RETRY; }
        pp = pte_l0(va); pte = *pp;
        if (!(pte & PTE_V) || !(pte & (PTE_R | PTE_W | PTE_X))) {               /* invalid leaf (or pointer at L0): install one */
            int code = (cause == 12) || is_code(va);   /* B11c fix: any instruction-fetch fault must get a code page (seed 104 idx 13: S-region alias fetch got a data pool page and executed junk) */
            *pp = mkpte(pa_of(code, rnd()), new_flags(cause, rr, code) | PTE_V); rp_sfence_va(va); return TL_RETRY;
        }
    } else { pp = e1; pte = p1; }                                               /* superpage leaf */
    uint32_t np = pte, ss = rp_sstatus(), csr = 0;
    if (pp == e1 && (pte & (0x3ffu << 10))) np &= ~(0x3ffu << 10);             /* misaligned superpage: align it */
    if (cause == 13 && (pte & PTE_X) && !(pte & PTE_R) && !(ss & SSTATUS_MXR) && (r & 0x80000u)) { rp_sstatus_set(SSTATUS_MXR); csr = 1; np |= PTE_A; }
    else np |= (cause == 12 ? PTE_X : cause == 15 ? (PTE_R | PTE_W) : PTE_R) | PTE_A | (cause == 15 ? PTE_D : 0);
    if ((np & PTE_W) && !(np & PTE_R)) np |= PTE_R;
    if (np & PTE_U) {                                                           /* S-mode access to a U page */
        if (cause == 12) np &= ~PTE_U;
        else if (!(ss & SSTATUS_SUM)) { if (r & 0x100000u) { rp_sstatus_set(SSTATUS_SUM); csr = 1; } else np &= ~PTE_U; }
    }
    if (np == pte && !csr) { last_c = 0; return dflt; }
    if (np != pte) {
        *pp = np;
        if (!(((np ^ pte) & ~(PTE_A | PTE_D)) == 0 && (r & 0x200000u))) rp_sfence_va(va);   /* A/D-only: sometimes no sfence (rule D4) */
    }
    return TL_RETRY;
}
// SPDX-License-Identifier: Apache-2.0
