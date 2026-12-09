/* B10a: static page-table builder: one L1 table plus a pool of L0 tables. Tables are identity-mapped (PA == pointer). */
#include "mmu.h"
#ifndef PT_L0_POOL
#define PT_L0_POOL 6
#endif
#define NROOT 2
static uint32_t l1r[NROOT][1024]    __attribute__((aligned(4096), section(".bss.pagetables")));
static uint32_t *l1 = 0;                                         /* current root (pt_use) */
static uint32_t l0[PT_L0_POOL][1024] __attribute__((aligned(4096), section(".bss.pagetables")));
static int l0_used;

static inline uint32_t mk_pte(uint32_t pa, uint32_t fl) { return ((pa >> 12) << 10) | fl; }

void pt_init(void) {
    for (int r = 0; r < NROOT; r++) for (int i = 0; i < 1024; i++) l1r[r][i] = 0;
    l1 = l1r[0];
    l0_used = 0;
}
void pt_use(int r)               { l1 = l1r[r]; }                 /* B10b: select the root map_*() builds into */
uint32_t root_pa_n(int r)        { return (uint32_t)l1r[r]; }
uint32_t satp_of(int r, uint32_t asid) { return (1u << 31) | ((asid & 0x1ffu) << 22) | (root_pa_n(r) >> 12); }
uint32_t *pte_l1(uint32_t va)    { return &l1[va >> 22]; }
uint32_t *pte_l0(uint32_t va) {                                    /* NULL unless L1 holds a pointer PTE */
    uint32_t e = l1[va >> 22];
    if (!(e & PTE_V) || (e & (PTE_R | PTE_W | PTE_X))) return 0;
    return (uint32_t *)((e >> 10) << 12) + ((va >> 12) & 0x3ffu);
}
int map_4m(uint32_t va, uint32_t pa, uint32_t fl) {
    if ((va | pa) & 0x3fffffu) return -3;
    l1[va >> 22] = mk_pte(pa, fl | PTE_V);
    return 0;
}
int map_4k(uint32_t va, uint32_t pa, uint32_t fl) {
    if ((va | pa) & 0xfffu) return -3;
    uint32_t i1 = va >> 22, i0 = (va >> 12) & 0x3ffu;
    if (!(l1[i1] & PTE_V)) {
        if (l0_used >= PT_L0_POOL) return -1;
        uint32_t *t = l0[l0_used++];
        for (int i = 0; i < 1024; i++) t[i] = 0;               /* fresh table: no stale leaves */
        l1[i1] = mk_pte((uint32_t)t, PTE_V);                   /* pointer PTE: R=W=X=0 */
    } else if (l1[i1] & (PTE_R | PTE_W | PTE_X)) {
        return -2;                                             /* a superpage already covers this */
    }
    uint32_t *t = (uint32_t *)((l1[i1] >> 10) << 12);
    t[i0] = mk_pte(pa, fl | PTE_V);
    return 0;
}
uint32_t root_pa(void) { return (uint32_t)l1; }          /* current root */
void build_identity_map(void) { map_4m(RAM_BASE, RAM_BASE, PTE_RWXAD); }

void sfence_all(void)          { __asm__ volatile("sfence.vma zero, zero" ::: "memory"); }
void sfence_va(uint32_t va)    { __asm__ volatile("sfence.vma %0, zero" :: "r"(va) : "memory"); }
void enable_paging(uint32_t asid) {
    uint32_t satp = (1u << 31) | ((asid & 0x1ffu) << 22) | (root_pa() >> 12);
    __asm__ volatile("csrw satp, %0\n\tsfence.vma zero, zero" :: "r"(satp) : "memory");
}
// SPDX-License-Identifier: Apache-2.0
