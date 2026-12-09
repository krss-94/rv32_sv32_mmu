/* B10a: shared declarations for the Sv32 bare-metal tests (original code). */
#ifndef MMU_H
#define MMU_H
#include <stdint.h>

#define PTE_V (1u<<0)
#define PTE_R (1u<<1)
#define PTE_W (1u<<2)
#define PTE_X (1u<<3)
#define PTE_U (1u<<4)
#define PTE_G (1u<<5)
#define PTE_A (1u<<6)
#define PTE_D (1u<<7)
#define PTE_RWXAD (PTE_R|PTE_W|PTE_X|PTE_A|PTE_D)

#define RAM_BASE   0x80000000u
#define DEMAND_BASE 0x40000000u          /* virtual range the default handler demand-maps */
#define DEMAND_END  0x40010000u

#define CAUSE_ECALL_U 8
#define CAUSE_ECALL_S 9
#define CAUSE_IPF 12
#define CAUSE_LPF 13
#define CAUSE_SPF 15

#define RESULT_PASS 0x600Du               /* final x31, read by the lockstep/runner scripts */
#define RESULT_FAIL 0xBAD0u

/* pt_build.c */
void     pt_init(void);                                   /* zero L1, reset the L0 pool */
int      map_4k(uint32_t va, uint32_t pa, uint32_t fl);   /* 0 ok, -1 L0 pool empty, -2 superpage in the way, -3 unaligned */
int      map_4m(uint32_t va, uint32_t pa, uint32_t fl);   /* 0 ok, -3 unaligned */
uint32_t root_pa(void);                                   /* current root */
void     pt_use(int r);                                   /* B10b: 2 roots (0,1); map_*() build into the selected one */
uint32_t root_pa_n(int r);
uint32_t satp_of(int r, uint32_t asid);
uint32_t *pte_l1(uint32_t va);
uint32_t *pte_l0(uint32_t va);                            /* NULL if L1 is not a pointer PTE */
void     build_identity_map(void);                        /* RAM 4 MiB superpage, RWX|A|D (covers the UART word at 0x80000000 too) */
void     enable_paging(uint32_t asid);                    /* csrw satp + sfence.vma */
void     sfence_all(void);
void     sfence_va(uint32_t va);

/* trap_s.c: counters filled by the default S handler; an optional hook may take a trap first and returns the resume PC */
extern volatile uint32_t trap_count, last_scause, last_stval, last_sepc;
extern uint32_t (*s_trap_hook)(uint32_t scause, uint32_t stval, uint32_t sepc);
uint32_t s_trap_c(uint32_t scause, uint32_t stval, uint32_t sepc);

/* rt.c */
void uart_puts(const char *s);
void uart_puthex(uint32_t v);
void test_done(const char *name, int ok) __attribute__((noreturn));
void fail(uint32_t scause, uint32_t stval, uint32_t sepc) __attribute__((noreturn));
void m_fatal(uint32_t mcause, uint32_t mepc, uint32_t mtval) __attribute__((noreturn));
void s_main(void);                                        /* each test defines this */
#endif
// SPDX-License-Identifier: Apache-2.0
