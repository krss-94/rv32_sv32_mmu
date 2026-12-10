/* shim for riscv-tests benchmarks/common/util.h: only what dhrystone needs */
#ifndef __UTIL_H
#define __UTIL_H
extern void setStats(int enable);
extern int printf(const char *fmt, ...);
extern unsigned int dh_rd_mcycle(void);
/* every Start_Timer()/Stop_Timer() read goes through dh_rd_mcycle(), which logs it so setStats(0) can print the exact timed-region cycles */
#define read_csr(reg) dh_rd_mcycle()
#endif
