# B10a results (bare-metal boot, page tables, S-trap handler, smoke tests)
Files: sw/mmu/{link_mmu.ld,crt0_mmu.S,mmu.h,pt_build.c,trap_s.S,trap_s.c,rt.c,Makefile,run_smoke.sh,tests/t_smoke_{boot,paging,demand}.c}, docs/decisions/D10.md. No RTL change.
Environment: same as B9c (Verilator 5.020 sims built from core@30fa157 + b8b..b9c patches, Spike d56c7ec -O0, riscv64-unknown-elf-gcc 13.2.0 with -march=rv32im_zicsr -mabi=ilp32 -O1 -ffreestanding -nostdlib -fno-builtin -mno-relax). Sims (md5): ablation 0/1/1 5abb1c74..., baseline 0/0/0 7703eb8d..., isol-only 0/1/0 f6b6867b..., B8b-only (no MMU) 741a5e6f....

## Tests
| Test | What it proves |
|---|---|
| t_smoke_boot | M-boot reaches S with satp=0; ecall from S is delegated (medeleg bit 9) to the S handler (scause 9, trap_count 1); the handler preserves the interrupted sp and re-arms sscratch (sp0 == sp1, ss0 == ss1, stacks differ) |
| t_smoke_paging | identity map (4 MiB superpage) + satp on; a 4 KiB mapping translates in both directions (store via VA seen at PA and the reverse); a 4 MiB read-only alias of RAM reads a .rodata word; no unexpected traps |
| t_smoke_demand | store page fault (scause 15, stval = faulting VA) on an unmapped VA is mapped by the handler and retried; then a load fault (scause 13) on a fresh page reads 0, is writable; trap_count exactly 2 (the retried accesses hit the TLB) |

## Results (commands: `make -C sw/mmu CC=riscv64-unknown-elf-gcc ...`, then `CORE=<core> SPIKE=<spike> SIM=<sim> bash sw/mmu/run_smoke.sh`)
Each test: Spike x31 = 0x600D, RTL x31 = 0x600D, Spike and RTL final register/memory state identical (sorted normalized diff), and the RTL UART build prints `PASS <name>`.
| Config | Result |
|---|---|
| ablation 0/1/1 | SMOKE PASS=3 FAIL=0 |
| baseline 0/0/0 | SMOKE PASS=3 FAIL=0 |
| isol-only 0/1/0 | SMOKE PASS=3 FAIL=0 |
Negative controls:
- RTL without MMU (B8b-only core): boot PASS (needs only S-mode traps), paging FAIL, demand FAIL.
- M1 crt0 without medeleg: boot and demand FAIL (traps land in M-mode: mcause 9 / 15), paging PASS (takes no trap).
- M2 handler that maps nothing: demand FAIL, others PASS.
- M3 trap exit without the sscratch swap-back: SURVIVED the first version of the boot test (sp silently stays on the handler stack, which is valid memory); the sp/sscratch checks were added, M3 is now killed by t_smoke_boot, and the three tests still pass unmutated.
- M4 satp PPN off by one page: paging and demand FAIL.
Handler disassembly reviewed (build/t_smoke_demand.dis): all 16 caller-saved registers (ra, t0-t2, a0-a7, t3-t6) saved and restored at matching offsets; sp/sscratch swapped at entry and again before sret; sepc written from a0 before a0 is restored; s_trap_c prologue saves ra/s0-s2; no compressed instructions in the image; crt0 CSR order mtvec, medeleg, MPP, stvec, sscratch, mepc, mret.

## Not run / limits
- Only the final-state compare (not per-commit lockstep; that is B11a). Spike and RTL differ in boot-time register state, handled by crt0 zeroing (D10 item 3).
- Configs with FUSION_EN=1 (B, D) not run (paging unsupported with fusion, D3). dmem/ifetch/sfence/old-lockstep suites not re-run (no RTL change in B10a).
- Smoke tests do not exercise U-mode, permission faults, A/D faults, ASIDs, or sfence forms: B10b.
- Cycle budget: bss clear is about 8K word stores (7 page-table pages + bss); runs use 400000 cycles.
