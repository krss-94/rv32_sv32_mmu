/* B10a: tiny runtime. UART writes (RTL: store to PA 0x80000000 prints on stderr; Spike has no UART there, the store
 * would hit RAM) exist only when built with -DUART_PRINT, so the Spike/lockstep builds stay UART-free.
 * Result convention: x31 = 0x600D (pass) / 0xBAD0 (fail) at the end, then spin. */
#include "mmu.h"
static void uart_putc(char c) {
#ifdef UART_PRINT
    *(volatile uint32_t *)RAM_BASE = (uint32_t)(unsigned char)c;
#else
    (void)c;
#endif
}
void uart_puts(const char *s) { while (*s) uart_putc(*s++); }
void uart_puthex(uint32_t v) {
    uart_puts("0x");
    for (int i = 28; i >= 0; i -= 4) uart_putc("0123456789abcdef"[(v >> i) & 15]);
}
void test_done(const char *name, int ok) {
    uart_puts(ok ? "PASS " : "FAIL "); uart_puts(name); uart_putc('\n');
    uint32_t code = ok ? RESULT_PASS : RESULT_FAIL;
    __asm__ volatile("mv x31, %0\n1: j 1b" :: "r"(code) : "t6");
    __builtin_unreachable();
}
void fail(uint32_t scause, uint32_t stval, uint32_t sepc) {
    uart_puts("S-TRAP scause="); uart_puthex(scause); uart_puts(" stval="); uart_puthex(stval);
    uart_puts(" sepc="); uart_puthex(sepc); uart_putc('\n');
    test_done("unexpected-trap", 0);
}
void m_fatal(uint32_t mcause, uint32_t mepc, uint32_t mtval) {
    uart_puts("M-TRAP mcause="); uart_puthex(mcause); uart_puts(" mepc="); uart_puthex(mepc);
    uart_puts(" mtval="); uart_puthex(mtval); uart_putc('\n');
    test_done("m-mode-trap", 0);
}
// SPDX-License-Identifier: Apache-2.0
