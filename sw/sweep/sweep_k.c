/* B13b: TLB-sweep kernels, run in S-mode with paging on. MAP=4K: RAM identity-mapped with 4 KiB pages; MAP=4M: one 4 MiB
 * identity superpage. Built with -DKERN=<0 data | 1 code | 2 mixed> -DKN=<pages> -DMAP4M=<0|1> -DREPS=<n>.
 * Markers (TB watches stores to PA 0x80000000/0x80000008): 'S' = kernel start, 'E' = kernel end; checksum -> 0x80000008.
 * Data kernel reads only (aliases RAM pages, never stores), so aliasing cannot corrupt code. */
#include "../mmu/mmu.h"
#ifndef KERN
#define KERN 0
#endif
#ifndef KN
#define KN 4
#endif
#ifndef MAP4M
#define MAP4M 0
#endif
#ifndef REPS
#define REPS 100
#endif
#define MK(c)  (*(volatile uint32_t *)RAM_BASE = (uint32_t)(c))
#define CKS(v) (*(volatile uint32_t *)(RAM_BASE + 8) = (uint32_t)(v))
extern char cpage0[];
#define DVA 0x10000000u         /* 4 KiB data aliases (4K mode): DVA + i*4096 -> RAM page i (read only) */
#define DSV 0x20000000u         /* superpage alias (4M mode): DSV + off -> RAM_BASE + off */
#define CVA 0x50000000u         /* code aliases (4K mode): CVA + i*4096 -> cpage0 + i*4096 (own physical leaf page per i) ; 4M mode: CSV + (cpage0-RAM_BASE) + i*4096, same physical page */
#define CSV 0x60000000u
static uint32_t lcg(uint32_t x) { return x * 1664525u + 1013904223u; }

static uint32_t kern_data(void) {
    uint32_t s = 0;
    for (int r = 0; r < REPS; r++)
        for (int i = 0; i < KN; i++) {
            volatile uint32_t *p = (volatile uint32_t *)((MAP4M ? DSV : DVA) + (uint32_t)i * 4096u);
            s += p[(i * 7) & 63] + p[64 + ((i * 13) & 63)] + p[128] + p[192 + (r & 63)];
        }
    return s;
}
static uint32_t kern_code(void) {
    uint32_t a = 0;
    for (int r = 0; r < REPS; r++)
        for (int i = 0; i < KN; i++) {
            uint32_t (*f)(uint32_t) = (uint32_t (*)(uint32_t))((MAP4M ? CSV + ((uint32_t)cpage0 - RAM_BASE) : CVA) + (uint32_t)i * 4096u);
            a = f(a) + 3;
        }
    return a;
}
static uint32_t buf[256];
static uint32_t kern_mixed(void) {                   /* insertion sort of 128 words + running checksum + mul/div: small footprint */
    uint32_t x = 12345, s = 0;
    for (int r = 0; r < REPS / 20; r++) {
        for (int i = 0; i < 128; i++) { x = lcg(x); buf[i] = x >> 8; }
        for (int i = 1; i < 128; i++) { uint32_t v = buf[i]; int j = i - 1; while (j >= 0 && buf[j] > v) { buf[j + 1] = buf[j]; j--; } buf[j + 1] = v; }
        for (int i = 0; i < 128; i++) s += buf[i] * (uint32_t)(i + 1) + (buf[i] / 7u);
    }
    return s;
}
void s_main(void) {
    pt_init();
    int bad = 0;
    if (MAP4M) {
        bad |= map_4m(RAM_BASE, RAM_BASE, PTE_RWXAD);
        bad |= map_4m(DSV, RAM_BASE, PTE_R | PTE_A);                       /* read-only alias */
        bad |= map_4m(CSV, RAM_BASE, PTE_R | PTE_X | PTE_A);               /* code alias, VA = CSV + (PA - RAM_BASE) */
    } else {
        for (uint32_t p = 0; p < 0x20000u; p += 4096u) bad |= map_4k(RAM_BASE + p, RAM_BASE + p, PTE_RWXAD);
        for (uint32_t i = 0; i < 32; i++) bad |= map_4k(DVA + i * 4096u, RAM_BASE + i * 4096u, PTE_R | PTE_A);
        for (uint32_t i = 0; i < 12; i++) bad |= map_4k(CVA + i * 4096u, (uint32_t)cpage0 + (i) * 4096u, PTE_R | PTE_X | PTE_A);
    }
    enable_paging(1);
    if (bad) test_done("sweep-map-failed", 0);
    MK('S');
    uint32_t r = KERN == 0 ? kern_data() : KERN == 1 ? kern_code() : kern_mixed();
    MK('E');
    CKS(trap_count ? (0xdead0000u | trap_count) : r);     /* any S-trap during the kernel poisons the checksum; the TB stops at this store */
    test_done("sweep", trap_count == 0);
}
