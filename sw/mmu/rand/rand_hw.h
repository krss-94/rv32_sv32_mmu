/* B11b: the few hardware touch points of the random-test engine, so the handler logic can also be unit-tested on a host (RP_HOST). */
#ifndef RAND_HW_H
#define RAND_HW_H
#include "../tl.h"
#ifdef RP_HOST
extern uint32_t host_sstatus;
extern uint32_t host_sfence_va_n, host_sfence_all_n;
static inline void rp_sfence_va(uint32_t va)  { (void)va; host_sfence_va_n++; }
static inline uint32_t rp_sstatus(void)       { return host_sstatus; }
static inline void rp_sstatus_set(uint32_t m) { host_sstatus |= m; }
#else
static inline void rp_sfence_va(uint32_t va)  { __asm__ volatile("sfence.vma %0, zero" :: "r"(va) : "memory"); }
static inline uint32_t rp_sstatus(void)       { uint32_t v; __asm__ volatile("csrr %0, sstatus" : "=r"(v)); return v; }
static inline void rp_sstatus_set(uint32_t m) { __asm__ volatile("csrs sstatus, %0" :: "r"(m) : "memory"); }
#endif
#endif
// SPDX-License-Identifier: Apache-2.0
