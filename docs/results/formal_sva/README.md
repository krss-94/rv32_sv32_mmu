# Unbounded Formal & SVA Proofs (OSS CAD Suite)

Proved with Yosys 0.71+230 (`yosys-slang` for bound SVA) + SymbiYosys + Boolector 3.2.4 (`formal/run_unbounded.sh`).
No new assumptions were added: k-induction closes via sound helper `assert`s proved from reset in `rtl/mmu/sv32_mmu_top.sv` (`SV32_FORMAL_PROVE_HELPERS`), `rtl/mmu/sv32_tlb.sv` (`a_no_ovl` under `SV32_FORMAL_TABLES_CONSISTENT` + `SV32_FORMAL_PROVE_HELPERS`), and `formal/mmu_top_formal.sv` (`SV32_FORMAL_SVA_PROVE`).

| Target | Mode / Solver | Result | Log |
|---|---|---|---|
| `sv32_mmu_top` (`dp`, `rr`, 2+2 entries) | `mode prove`, depth 15, Boolector | PASS (unbounded, both modes) | `mmu_top_prove_dp.log`, `mmu_top_prove_rr.log` |
| `sv32_tlb` (`g0`, `g1`, `inv`) | `mode prove`, depth 20, Boolector | PASS (unbounded, all 3) | `tlb_prove_g0.log`, `tlb_prove_g1.log`, `tlb_prove_inv.log` |
| `sv32_tlb` structural (`n2`, `n4`) | `mode prove`, depth 16, Boolector | PASS (unbounded, 2 & 4 entries) | `tlb_struct_prove_n2.log`, `tlb_struct_prove_n4.log` |
| 16 bound SVA (`formal/sv32_mmu_sva_imm.sv`) | `mode prove`, depth 15, `yosys-slang` + Boolector | PASS (unbounded, `dp` & `rr`) | `sva_prove_dp.log`, `sva_prove_rr.log` |

Sanity checks:
- Non-vacuity (`mmu_top_cover_dp.log`): 15/15 reachable covers hit; only `c_same_tag_fill` (I/D) is unreached, matching `a_no_same_tag_fill`.
- Planted bugs: disabling `d_discard` fails `mmu_top_prove_dp` (`a_d_no_stale_fill`, `a_no_gen_mismatch`, `mmu_top_planted_bug_dp.log`); tightening `rd_cnt <= 1` fails `sva_prove_dp` (`dut.u_sva.a_max_two_reads`, `sva_prove_planted_bug_dp.log`).
- CI parity: `make lint`, `make sva`, `make formal`, and `make mutants` pass under Ubuntu 24.04 system Yosys 0.33.
