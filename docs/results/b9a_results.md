# B9a results — ITLB + walker on the fetch path (data side untranslated)
**STATUS: BUILT AND VERIFIED (Verilator 5.020 apt, Spike d56c7ec built from source, riscv64-unknown-elf-gcc 13).** Core cloned from krss-94/riscv-fusion-isolation-pipeline@30fa157, b8b_core.patch then b9a_over_b8b.patch applied (patched files byte-identical to rtl/core_patches/b9a/rtl). Build: no UNOPTFLAT; only the old muldiv_iter LATCH and BR_CMP_EN/ISOL_EN width warnings.

## What was written
- `rtl/core_patches/b9a/rtl/core_top_pipelined.sv`, `trap_unit.sv` (rest of the core = B8b files, unchanged); `b9a_over_b8b.patch` (apply after `b8b_core.patch`).
- `sw/test/stage_ifetch/` 9 tests: identity, remap4k, super, nox (cause 12), upage (cause 12), satp_write, demand_map (handler maps + sfence + mret retry), shadow_taken (older taken branch suppresses an unmapped next-page fetch), shadow_fall (same layout, real fault).
- `scripts/wc_build_b9a.sh`, `scripts/run_lockstep_ifetch.sh`, D7, arch_spec section 12.

## Acceptance (prompt) vs state
| Item | State |
|---|---|
| 9 fetch tests pass in lockstep vs Spike | PASS 9/9, ORDERED commit-order ok on all 9 (config 0 1 1) |
| old 92-suite unchanged (5 configs), 15 stage_smode still pass | 92/92 and smode 15/15 on configs A,B,C,D and ablation; only ordered diff: t_smode_csr_masks (pre-mask raw reads, same as B8b) |
| waveform miss -> walk -> fill -> retry | NOT PRODUCED (tap not run) |
| debug counters + windowed tap | written; counters/tap not inspected |
| walker arbitration documented | done (arch_spec section 12) |
| walker kill + generation bit | NOT DONE as written: no PTW kill exists (B7 contract 2); replaced by hold-request/orphan (D7) |

## Risks I know about (check first when you run it)
1. `hazard_unit.sv` was not available: I assumed `flush_id`/`flush_ex` follow `pc_redirect` and `stall_exmem` does not depend combinationally on `pc_redirect`. UNOPTFLAT in the build log = that assumption is wrong (see D7).
2. Tests assume Spike lets S-mode run with paging and no PMP setup, as the 15 stage_smode tests already do with paging off.
3. `.org` layouts in the tests assume `.text` starts at 0x80000000 (as in link_spike.ld) and tests stay below 0x10000.
4. Fusion lookahead is wrong across pages: build with FUSION_EN=0.
5. The orphan state machine, the satp context freeze and the fault hold are the parts most likely to have bugs; the shadow tests and demand_map exercise them.
6. Spike trap tests need `--instructions=100000` (already in the script).

## Verification run (this session)
Sim md5: ablation(0 1 1) b1b83ed4..., A(0 0 0) 15e3865a..., B(1 0 0) 046b9372..., C(0 1 0) 416481c9..., D(1 1 0) 8b2014e2.... ifetch tests run only on FUSION_EN=0 (D3). Not done: waveform, orphan/redirect-during-walk path coverage check, standalone_checks.sh, Vivado/timing, fresh-clone rebuild.
