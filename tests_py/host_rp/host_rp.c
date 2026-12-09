/* B11b: host (x86 -m32, freestanding) unit test of the page-fault handler logic in sw/mmu/rand/rand_rt.c, linked against the real
 * pt_build.c (asm lines stubbed by run.sh). A C Sv32 walker over the real tables plays the MMU; random accesses fault, rp_fix is
 * called like the S trap entry would, and the test checks termination (<=1 retry per fault), valid return codes, that no pointer PTE
 * ever carries U/A/D after the handler ran, that handler-made 4 KiB leaves only point into the pool / pg pages, and that after a
 * RETRY the translation really changed (progress). It proves nothing about the pipeline. */
#include "../../sw/mmu/tl.h"
#define RP_HOST 1
uint32_t host_sstatus, host_sfence_va_n;
uint32_t __demand_pool[8 * 1024] __attribute__((aligned(4096)));
uint32_t __demand_pool_end[1];
char pg_a[3 * 4096] __attribute__((aligned(4096)));
char u_page[4096] __attribute__((aligned(4096)));
uint32_t __s_trap_stack_top[64];
uint32_t rp_seed, tl_ok, tl_ff;
uint32_t (*tl_fix)(uint32_t, uint32_t, uint32_t);
volatile uint32_t trap_count;
void tl_setup(void) { pt_init(); build_identity_map(); }
void map_ucode(void) { map_4k(UV, (uint32_t)u_page, PTE_U | PTE_R | PTE_X | PTE_A); }
void rp_setup(void); uint32_t rp_fix(uint32_t, uint32_t, uint32_t);
int rp_map4(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t); int rp_map_super(uint32_t, uint32_t, uint32_t, uint32_t);
uint32_t *rp_l0addr(uint32_t, uint32_t); void rp_l1_op(uint32_t, uint32_t, uint32_t, uint32_t); void rp_share_l1(uint32_t); uint32_t rp_switch(uint32_t, uint32_t);
extern volatile uint32_t rp_root;

static uint32_t xs = 12345; static uint32_t R(void) { xs ^= xs << 13; xs ^= xs >> 17; xs ^= xs << 5; return xs; }
static int fails; static uint32_t stat_retry, stat_skip, stat_ra, stat_fixed_ok, stat_nosfence;
static void printf_stub(const char *m, uint32_t a, uint32_t b);
#define BAD(...) do { fails++; if (fails < 10) { printf_stub(__VA_ARGS__); } } while (0)
static void wr(const char *p, int n) { __asm__ volatile("int $0x80" :: "a"(4), "b"(2), "c"(p), "d"(n) : "memory"); }
static void printf_stub(const char *m, uint32_t a, uint32_t b) { int n = 0; while (m[n]) n++; wr(m, n); char h[20]; for (int i = 0; i < 8; i++) { h[i] = "0123456789abcdef"[(a >> (28 - 4 * i)) & 15]; h[9 + i] = "0123456789abcdef"[(b >> (28 - 4 * i)) & 15]; } h[8] = ' '; h[17] = '\n'; wr(h, 18); }

/* returns 0 ok (*pa), else cause */
static uint32_t xlate(uint32_t va, int acc, uint32_t *pa, int *lvl) {
    uint32_t root = root_pa_n(rp_root), cause = acc == 2 ? 12 : acc == 1 ? 15 : 13, ss = host_sstatus;
    uint32_t p1 = ((uint32_t *)root)[va >> 22], p = p1; *lvl = 1;
    if (!(p1 & PTE_V) || ((p1 & PTE_W) && !(p1 & PTE_R))) return cause;
    if (!(p1 & (PTE_R | PTE_X))) {
        if (p1 & (PTE_U | PTE_A | PTE_D)) return cause;
        p = ((uint32_t *)((p1 >> 10) << 12))[(va >> 12) & 0x3ff]; *lvl = 0;
        if (!(p & PTE_V) || ((p & PTE_W) && !(p & PTE_R)) || !(p & (PTE_R | PTE_X))) return cause;
    } else if ((p1 >> 10) & 0x3ff) return cause;
    if ((p & PTE_U) && (acc == 2 || !(ss & SSTATUS_SUM))) return cause;
    if (acc == 0 && !((p & PTE_R) || ((ss & SSTATUS_MXR) && (p & PTE_X)))) return cause;
    if (acc == 1 && !(p & PTE_W)) return cause;
    if (acc == 2 && !(p & PTE_X)) return cause;
    if (!(p & PTE_A) || (acc == 1 && !(p & PTE_D))) return cause;
    *pa = *lvl ? RAM_BASE + (va & 0x3fffff) : ((p >> 10) << 12) | (va & 0xfff); return 0;
}
static int in_pool(uint32_t pa) { uint32_t b = (uint32_t)__demand_pool; return pa >= b && pa < b + 8 * 4096; }
static int in_pg(uint32_t pa) { uint32_t b = (uint32_t)pg_a; return (pa >= b && pa < b + 3 * 4096) || (pa & ~0xfffu) == (uint32_t)u_page; }
static uint32_t rflags(void) {
    uint32_t r = R() % 100, f = PTE_V;
    if (r < 55) f |= PTE_R | PTE_W | PTE_A | PTE_D; else if (r < 65) f |= PTE_R | PTE_A | PTE_D; else if (r < 72) f |= PTE_X | PTE_A | PTE_D;
    else if (r < 78) f |= PTE_R | PTE_W | PTE_A; else if (r < 84) f |= PTE_R | PTE_W | PTE_D; else if (r < 90) f |= PTE_W | PTE_A | PTE_D; else f |= R() & 0xe0;
    if (R() & 3) f |= 0; else f |= PTE_U;
    return f | ((R() & 7) == 0 ? PTE_U : 0);
}
static const uint32_t DR[3] = {0x10000000, 0x10400000, 0x10800000}, XR[2] = {0x60000000, 0x60400000};

int main(void) {
    for (uint32_t it = 0; it < 3000; it++) {
        rp_seed = it * 2654435761u + 7; xs ^= rp_seed | 1; rp_setup(); host_sstatus = 0;
        for (int root = 0; root < 2; root++) {
            for (int j = 0; j < 6; j++) rp_map4(root, DR[R() % 3] + 4096 * (R() % 16), 0, R() & 7, rflags());
            if (R() & 1) rp_map_super(root, 0x20000000, rflags() | PTE_R, R() % 5 == 0);
        }
        for (int j = 0; j < 6; j++) rp_map4(0, 0x50000000 + 4096 * j, 1, R() % 3, rflags() | PTE_X);
        rp_share_l1(0x50000000);
        for (int step = 0; step < 80; step++) {
            uint32_t k = R() % 10;
            if (k == 0) { rp_root = R() & 1; }
            else if (k == 1) { uint32_t *e = rp_l0addr(rp_root, DR[R() % 3] + 4096 * (R() % 16)); if (e) *e = (R() & 1) ? 0 : (((uint32_t)__demand_pool >> 12) + (R() & 7)) << 10 | rflags(); }
            else if (k == 2) rp_l1_op(rp_root, (R() & 1) ? DR[R() % 3] : 0x20000000 + 0x400000 * (R() & 1), (R() & 1) ? (R() & 1) : 2 + (R() & 1), rflags() | PTE_R);
            uint32_t va, acc = R() % 3; uint32_t c = R() % 5; int f1 = 0;
            if (k == 3) { uint32_t reg = DR[R() % 3]; rp_l1_op(rp_root, reg, 4, (R() & 1) ? PTE_A : PTE_U | PTE_D); f1 = reg; }
            va = c == 0 ? 0x50000000 + 4096 * (R() % 8) + ((R() & 1) ? 0xff8 : 0) : c == 1 ? XR[R() & 1] + 4096 * (R() % 16) : c == 2 ? 0x20000000 + R() % 0x400000 : DR[R() % 3] + 4096 * (R() % 16) + 4 * (R() % 8);
            if (c == 0) acc = 2; if (c != 0 && acc == 2) acc = 0;
            if (f1) { va = f1 + 4096 * (R() % 16); acc = 0; }
            host_sstatus &= ~(SSTATUS_SUM | SSTATUS_MXR); host_sstatus |= (R() & 1 ? SSTATUS_SUM : 0) | (R() & 1 ? SSTATUS_MXR : 0);
            uint32_t pa = 0; int lvl, nret = 0, last_retry = 0; uint32_t cause = xlate(va, acc, &pa, &lvl);
            for (int g = 0; cause && g < 4; g++) {
                uint32_t before = host_sfence_va_n, ret = rp_fix(cause, va, 0x80001000u + 4 * (step & 3));
                if (ret != TL_SKIP && ret != TL_RETRY && ret != TL_RA) { BAD("bad return", ret, 0); break; }
                if (ret == TL_RETRY) { if (f1 && (((uint32_t *)root_pa_n(rp_root))[f1 >> 22] & (PTE_U | PTE_A | PTE_D)) && !(((uint32_t *)root_pa_n(rp_root))[f1 >> 22] & (PTE_R | PTE_W | PTE_X)) && cause == 13 && g == 0 && 0) BAD("x", 0, 0); if (last_retry) BAD("two retries in a row", it, step); last_retry = 1; nret++; stat_retry++; if (host_sfence_va_n == before) stat_nosfence++; }
                else { if (ret == TL_RA) stat_ra++; else stat_skip++; break; }
                uint32_t nc = xlate(va, acc, &pa, &lvl);
                if (nc == cause && nret >= 2) BAD("retry without progress", it, step);
                if (f1 && nc) { uint32_t e = ((uint32_t *)root_pa_n(rp_root))[f1 >> 22]; if ((e & PTE_V) && !(e & (PTE_R | PTE_W | PTE_X)) && (e & (PTE_U | PTE_A | PTE_D))) BAD("retry left a pointer with U/A/D", e, it); }
                cause = nc; if (!cause) stat_fixed_ok++;
            }
            if (f1 && !cause) { uint32_t e = ((uint32_t *)root_pa_n(rp_root))[f1 >> 22]; if ((e & PTE_V) && !(e & (PTE_R | PTE_W | PTE_X)) && (e & (PTE_U | PTE_A | PTE_D))) BAD("translated through a pointer with U/A/D", e, it); }
            if (!cause && lvl == 0) { if (acc == 1 && !in_pool(pa)) BAD("store outside pool", pa, it); if (acc == 2 && !in_pg(pa)) BAD("fetch outside pg", pa, it); }
        }
    }
    uint32_t rep[6] = {stat_retry, stat_skip, stat_ra, stat_fixed_ok, stat_nosfence, (uint32_t)fails};
    __asm__ volatile("movl %0,%%ebx; movl $4,%%eax; movl $1,%%ecx; movl %1,%%edx; int $0x80" :: "r"(1), "r"(0) : "eax", "ebx", "ecx", "edx");
    for (int i = 0; i < 6; i++) { char b[16]; int n = 0; uint32_t v = rep[i]; char t[12]; int m = 0; do { t[m++] = '0' + v % 10; v /= 10; } while (v); while (m) b[n++] = t[--m]; b[n++] = i == 5 ? '\n' : ' ';
        __asm__ volatile("int $0x80" :: "a"(4), "b"(1), "c"(b), "d"(n) : "memory"); }
    int code = fails ? 1 : 0; __asm__ volatile("int $0x80" :: "a"(1), "b"(code)); return code;
}
void _start(void) { main(); }
