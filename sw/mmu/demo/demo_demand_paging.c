/* B10c: demand-paging demo. S mode touches an unmapped 64 KiB window; the S trap handler maps one page per fault and
 * retries. Then a 16-page pattern workload, then a U-mode program that touches an S-only page and is killed.
 * Output goes to the UART word (PA 0x80000000). The same binary runs on the RTL and on Spike (see run_demo.sh). */
#include "../mmu.h"
#define NPAGES   16u
#define UVA      0x30000000u
#define U_LD     (UVA + 0x00)
#define U_ST     (UVA + 0x10)
#define SSTATUS_SPP (1u << 8)
extern uint32_t __demand_pool[], __demand_pool_end[], u_ret_pc;
extern char u_page[];
uint32_t run_u(uint32_t uva, uint32_t a0, uint32_t a1);

static volatile uint32_t demand_faults, pages_mapped, u_exits, u_kills, kill_cause, kill_tval;
static volatile uint32_t secret = 0x5ec2e7u;                 /* lives in the S-only identity superpage */

static void put_dec(uint32_t v) {
    char b[11]; int i = 10; b[10] = 0;
    do { b[--i] = (char)('0' + v % 10u); v /= 10u; } while (v);
    uart_puts(b + i);
}
static void field(const char *k, uint32_t v) { uart_puts(k); uart_puthex(v); }

static uint32_t handler(uint32_t cause, uint32_t tval, uint32_t epc) {
    uint32_t ss; __asm__ volatile("csrr %0, sstatus" : "=r"(ss));
    if (!(ss & SSTATUS_SPP)) {                               /* trap from U: end the U program, never map for it */
        if (cause == CAUSE_ECALL_U) u_exits++;
        else {
            u_kills++; kill_cause = cause; kill_tval = tval;
            field("  [kill] U fault cause=", cause); field(" stval=", tval); uart_puts(" -> process killed\n");
        }
        __asm__ volatile("csrs sstatus, %0" :: "r"(SSTATUS_SPP));
        return u_ret_pc;
    }
    if ((cause == CAUSE_LPF || cause == CAUSE_SPF) && tval >= DEMAND_BASE && tval < DEMAND_END) {
        uint32_t *page = __demand_pool + 1024u * pages_mapped;
        if (page + 1024 > __demand_pool_end) fail(cause, tval, epc);
        for (int i = 0; i < 1024; i++) page[i] = 0;          /* never hand out stale memory */
        if (map_4k(tval & ~0xfffu, (uint32_t)page, PTE_R | PTE_W | PTE_A | PTE_D) != 0) fail(cause, tval, epc);
        sfence_va(tval);
        demand_faults++; pages_mapped++;
        field("  [fault] cause=", cause); field(" stval=", tval); field(" -> mapped PA=", (uint32_t)page); uart_puts("\n");
        return epc;                                          /* retry the faulting instruction */
    }
    fail(cause, tval, epc);
}

static uint32_t pat(uint32_t p, uint32_t w) { return 0xa5000000u ^ (p << 16) ^ (w * 0x9u); }

void s_main(void) {
    int ok = 1;
    s_trap_hook = handler;
    pt_init(); build_identity_map();
    if (map_4k(UVA, (uint32_t)u_page, PTE_U | PTE_R | PTE_X | PTE_A) != 0) ok = 0;
    uart_puts("== Sv32 demand paging demo ==\n");
    enable_paging(1);
    uart_puts("paging on\n");

    uart_puts("[1] first touch: read 4 unmapped pages\n");
    for (uint32_t p = 0; p < 4; p++)
        if (*(volatile uint32_t *)(DEMAND_BASE + p * 4096u) != 0) ok = 0;

    uart_puts("[2] write a pattern across 16 pages\n");
    for (uint32_t p = 0; p < NPAGES; p++) {
        volatile uint32_t *v = (volatile uint32_t *)(DEMAND_BASE + p * 4096u);
        for (uint32_t w = 0; w < 1024; w += 16) v[w] = pat(p, w);
        v[1023] = pat(p, 1023);
    }
    uart_puts("[3] read back and verify\n");
    uint32_t bad = 0;
    for (uint32_t p = 0; p < NPAGES; p++) {
        volatile uint32_t *v = (volatile uint32_t *)(DEMAND_BASE + p * 4096u);
        for (uint32_t w = 0; w < 1024; w += 16) bad += v[w] != pat(p, w);
        bad += v[1023] != pat(p, 1023);
        bad += __demand_pool[1024u * p] != pat(p, 0);   /* physical view: first-touch order = page order */
    }
    uart_puts("  mismatches="); put_dec(bad); uart_puts("\n");
    ok &= bad == 0;

    uart_puts("[4] user mode\n");
    run_u(U_LD, UVA, 0);                                     /* legal: read own code page */
    ok &= u_exits == 1 && u_kills == 0;
    uart_puts("  U read of its own page: ok\n");
    uart_puts("  U tries to read an S-only page\n");
    run_u(U_LD, (uint32_t)&secret, 0);
    ok &= u_kills == 1 && kill_cause == CAUSE_LPF && kill_tval == (uint32_t)&secret;
    uart_puts("  U tries to overwrite it\n");
    run_u(U_ST, (uint32_t)&secret, 0);
    ok &= u_kills == 2 && kill_cause == CAUSE_SPF && kill_tval == (uint32_t)&secret;
    ok &= secret == 0x5ec2e7u;
    uart_puts("  kernel still alive, secret "); uart_puts(secret == 0x5ec2e7u ? "intact\n" : "CORRUPTED\n");

    uart_puts("summary: demand faults="); put_dec(demand_faults);
    uart_puts(" pages mapped="); put_dec(pages_mapped);
    uart_puts(" user processes killed="); put_dec(u_kills); uart_puts("\n");
    ok &= demand_faults == NPAGES && pages_mapped == NPAGES;
    test_done("demo_demand_paging", ok);
}
// SPDX-License-Identifier: Apache-2.0
