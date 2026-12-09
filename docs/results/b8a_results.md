# B8a results — privilege state + S-mode CSRs (paging off)

Core: krss-94/riscv-fusion-isolation-pipeline @ 30fa157, patched on a COPY (`rtl/core_patches/b8a/`, `b8a_core.patch` applies with `patch -p1` from the core root; verified to reproduce the patched files). Nothing was edited in place.

## What changed
- `csr_file.sv`: 2-bit `priv` (reset M, written only via the `priv_we/priv_wdata` hook, tied 0 in the core until B8b); `mstatus` (SIE MIE SPIE MPIE SPP MPP MPRV SUM MXR, MPP=2 legalised to U), `sstatus` as masked view of mstatus, `stvec` (bit1 cleared), `sscratch`, `sepc` (bit0 cleared), `scause`, `stval`, `satp` (storage only), `medeleg` (mask 0xB304 = causes 2,8,9,12,13,15; bit 11 = 0), `mideleg` read-only 0. Output `csr_illegal`: `priv < addr[9:8]`, or a write attempt to a read-only CSR (`addr[11:10]==3`).
- `core_top_pipelined.sv` (3 hunks): CSR access violation feeds the existing illegal-instruction trap; an illegal CSR op writes no rd and no CSR; `csrrs/csrrc` with rs1=x0 no longer reaches the CSR write port (its EX/MEM `is_csr` is gated by "op writes").
- Trap and return behaviour unchanged (still M-only, mcause 2). decoder, trap_unit, fusion logic untouched.

## Evidence (all run in this session)
| Check | Result |
|---|---|
| Verilator lint, original vs patched core | identical (1 pre-existing LATCH in muldiv_iter.sv) |
| `tb_unit/tb_csr_file.sv` (masks, sstatus view, medeleg/mideleg, trap path leaves mstatus alone, access rules for U/S/M via the priv hook) | 38 checks, 0 errors |
| Differential regression, original-RTL sim vs patched-RTL sim, identical commit trace required, 107 existing tests (stage2 21, stage5_only 6, stage2_random 50, stage2_random_cf 30) | 106 identical, 1 differs (see below) |
| Directed core tests `sw/test/stage_smode/` (`scripts/b8a_checks.sh`) | 24/24 on patched core; same tests fail on the original core (negative control) |

Differing test: `t_fusion_muldiv_isol_branch` reads mhpmcounter4 three times. Original: `0x3, 0xb, 0xb` (the third read returned a stale value forwarded from the older `csrrs x11,..,x0`, which never wrote). Patched: `0x3, 0xb, 0xd`. The patched value is the live counter; the test's own standalone rule (x10 <= x11 <= x12) holds in both. This is a behaviour change caused by the "csrrs rs1=x0 must not write" rule.

## NOT verified (read this)
- **No Spike lockstep.** Spike is not installable in this sandbox. The "92/92 vs Spike" acceptance is NOT demonstrated; the regression above is original-RTL vs patched-RTL, which shows "no change in behaviour", not "matches Spike". Run `harness/run_lockstep_pipeline.sh` and `run_all_configs.sh` on your VM.
- Only one configuration was built: FUSION_EN=0, ISOL_EN=1, BR_CMP_EN=0. The other four configs were not built or run.
- Build used workarounds for Verilator 5.020 (no `--trace-saif`, UNOPTPUBLIC pragmas stripped, `--public-flat-rw`, SAIF stubbed in a build-only copy of tb_pipeline.cpp). The repo files carry none of these; your newer Verilator should not need them.
- U/S illegal-access behaviour is verified only in `csr_file` (unit TB). In the core, priv is stuck at M until B8b, so no core test can run in U/S.
- Directed test expected values come from the privileged spec and the choices below, not from Spike.

## Choices that may differ from Spike (check at lockstep)
- `medeleg` writable mask is the 6 causes in the prompt (0xB304); Spike's mask is wider.
- `sepc` clears bit0 only; `stvec` clears bit1. Verify against Spike for IALIGN=32.
- Unimplemented CSR addresses keep the old behaviour (read 0, write dropped, no trap); Spike traps. `misa`, `mscratch`, `mie`, `mip`, `mcounteren` are still absent.
- CSR immediate forms (CSRRWI/SI/CI) still decode as illegal.
