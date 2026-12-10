#include "mmu.h"
unsigned int svc_cycles(void){
    register uint32_t r0 __asm__("a0") = 3, r1 __asm__("a1") = 0, r2 __asm__("a2") = 0, r3 __asm__("a3") = 0;
    __asm__ volatile("mret" : "+r"(r0), "+r"(r1), "+r"(r2) : "r"(r3) : "memory");   /* illegal in S -> M service */
    return r0;
}
static void pc(char c){ *(volatile unsigned char *)0x80000000u = (unsigned char)c; }
static void ps(const char *s){ while(*s) pc(*s++); }
static void pd(uint32_t v, int base){ char b[12]; int i=0; if(!v) b[i++]='0'; while(v){ uint32_t d=v%base; b[i++]= d<10?'0'+d:'a'+d-10; v/=base; } while(i) pc(b[--i]); }
extern int bench_main(int, char **);
#ifdef PG_4K
static void build_identity_4k(void){ for (uint32_t pa = RAM_BASE; pa < RAM_BASE + 0x20000u; pa += 4096u) map_4k(pa, pa, PTE_RWXAD); }
#endif
void s_main(void){
    pt_init();
#ifdef PG_4K
    build_identity_4k();
#else
    build_identity_map();
#endif
    enable_paging(1);
    uint32_t sat; __asm__ volatile("csrr %0, satp" : "=r"(sat));
    /* empty timed region: two back-to-back service calls, 5 samples */
    uint32_t mn = 0xffffffffu;
    for (int i = 0; i < 5; i++){ uint32_t a = svc_cycles(); uint32_t b = svc_cycles(); if (b - a < mn) mn = b - a; }
    ps("PG satp=0x"); pd(sat,16); ps(" empty_region_cycles="); pd(mn,10); pc(10);
    bench_main(0, 0);
    for(;;);
}
