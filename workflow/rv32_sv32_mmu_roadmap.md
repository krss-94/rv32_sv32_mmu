# `rv32_sv32_mmu` — Complete Roadmap

Parameterized RISC-V **Sv32 MMU** (split I/D TLB + 2-level hardware page-table walker) integrated into your existing pipelined RV32IM core (`~/ooo`), verified in lockstep against Spike with paging on, formally proven, mutation-tested, timed in Vivado, and demonstrated with real bare-metal C doing paging, page-fault recovery and demand mapping.

Duration: **7 weeks** (3-week compressed version in §14). Budget: ₹0 (all open tools + your existing Vivado flow).

---

## 0. Why this project, in one paragraph

Your resume already shows CPU microarchitecture (RV32IM pipeline, fusion/isolation study, RSD, TAGE-SC-L). The MMU adds what those don't: **privileged-architecture work (S-mode, traps, CSRs)**, **a reusable verified IP block** (TLB + PTW), **formal proofs on a nontrivial FSM**, and **real C running on virtual memory on your own CPU**. It targets CPU-arch / SMMU / RISC-V-IP teams (Qualcomm, Arm, InCore, Mindgrove). It does *not* cover CDC/RDC or low-power. That's the honest trade-off vs. `lpi_axi4_bridge`.

**Secret advantage you have:** Spike models Sv32. Your existing lockstep harness (`run_lockstep_pipeline.sh`) becomes a *golden-reference check of address translation*, which most student MMU projects cannot claim.

---

## 1. Definition of Done (the scorecard you will publish)

| Item | Target |
|---|---|
| Spike lockstep, paging enabled | 100% of directed + random programs, 0 divergences |
| Directed tests | ≥ 40 (basic, superpage, permissions, A/D, ASID, sfence, faults, recovery) |
| Random verification | ≥ 5 seeds × ≥ 1,000 random page-table + program pairs, 0 mismatches |
| Standalone TLB/PTW (cocotb/PyUVM vs Python Sv32 model) | 100% functional coverage, ≥ 10,000 translations/seed |
| Formal (SymbiYosys) | TLB (2–4 entries) + PTW FSM proven unbounded (k-induction) + anti-vacuity covers |
| Mutation | ≥ 90% MCY kill on `sv32_ptw` + `tlb`; 12 hand-planted RTL bugs 12/12 caught |
| Vivado | Post-route WNS ≥ 0, utilization table, TLB-size sweep, **all numbers measured** |
| Software | Bare-metal C: boot → enable paging → fault → S-mode handler maps page → retry succeeds |
| Microarch sweep | TLB entries (2/4/8/16) vs. cycles on Embench/CoreMark under paging |
| CI | Green GitHub Actions (lint + formal + short sim) |
| Repro | `make all` prints pass/fail table |

Rule: **no number goes in the README or on the resume until it comes from a log in `docs/reports/`.**

---

## 2. Scope freeze (decided now, don't reopen)

**In scope**
- Sv32 only: 32-bit VA, 2-level walk, 4 KiB pages + 4 MiB superpages.
- Privilege: M, S, U. Minimal S-mode subset (see §4).
- Separate ITLB and DTLB, fully-associative, parameterized (default I=4, D=8).
- One shared hardware PTW with I/D arbiter, memory access through the core's data port.
- `sfence.vma` (all four rs1/rs2 forms), ASID (9-bit), global pages.
- Svade-style A/D handling: **fault if A=0, or D=0 on store** (software sets bits). Simpler and formally cleaner than hardware update.
- Page faults: causes 12 (instr), 13 (load), 15 (store).

**Out of scope (write these under "Honest Limitations")**
- Sv39/Sv48, hypervisor/H-ext, PMP, Svpbmt, Svnapot.
- Hardware A/D update, A extension (core is RV32IM, so no AMO faults).
- Misaligned cross-page accesses (your dmem path only supports full-word stores anyway).
- Multi-core TLB shootdown, IOMMU/SMMU.
- Physical address > 32 bits: **`PA_W` parameter, default 32** (core memory map is 32-bit). Sv32 allows 34; the PPN1 upper 2 bits are checked/ignored per the parameter and documented.

---

## 3. Day-0 audit of your current core (before any new RTL)

Do this first; it decides integration cost. Write findings to `docs/audit_core.md`.

| Question to answer from your RTL | Why it matters |
|---|---|
| Does `csr_file.sv` have privilege-level state, `mstatus.MPP/MPRV/MXR/SUM`, `medeleg/mideleg`, `mret`? | Determines how big the S-mode retrofit is (Week 3) |
| What exactly traps today (illegal instr, ecall, ...)? How precise is flush with `stall_memwb` / `flush_ex`? | Page faults must reuse the same precise-flush path |
| Where is the address generated (EX) vs. memory accessed (MEM), and is dmem read combinational or registered? | Fixes where DTLB lookup lives (decision D1 below) |
| IF-side: is imem fetch combinational from `pc`, or registered? | Fixes ITLB placement (decision D2) |
| Is there a free dmem port slot for the PTW, or does the PTW steal cycles via stall? | PTW arbitration design |
| **Fusion (`pend2`) interaction**: idiom5 = ADD + zero-offset LW. A load page fault on the fused LW while `pend2` holds a deferred write must stay precise | Known-risk interaction; see §9 |
| Which Spike `--isa` / config makes Spike match your core (M + Zicsr + S + U)? | Lockstep still works with paging |
| Does Spike's A/D behavior (trap vs. hardware update) match Svade? | Must match, or tests diverge on first A=0 page |

**Decisions to lock after audit (record as ADRs in `docs/decisions/`)**
- **D1** DTLB lookup placement: (a) in MEM from the registered EX/MEM address — preferred, keeps ALU path short; (b) in EX — shorter pipeline, longer critical path.
- **D2** ITLB placement: lookup in IF from `pc`; miss stalls IF only.
- **D3** Run the MMU baseline with `FUSION_EN=0` (config A_baseline) first; re-enable fusion only in Week 5 after the precise-exception proof (§9).

---

## 4. Architecture

```
                 +-------------------------------------------+
   IF  pc ------>|  ITLB (I_ENTRIES)  --hit--> pa -> imem    |
                 |      | miss                               |
                 |      v                                    |
                 |  +-----------+   mem req   +-----------+  |
                 |  | PTW arb   |<----------->| dmem port |  |
                 |  |  (I > D?) |             +-----------+  |
                 |  |  sv32_ptw |                            |
                 |  +-----------+                            |
                 |      ^ miss                               |
   MEM addr ---->|  DTLB (D_ENTRIES)  --hit--> pa -> dmem    |
                 +-------------------------------------------+
        |                    |                     |
   priv/satp/mstatus     fault{cause,tval}    sfence.vma flush
   (from csr_file)       -> trap unit         (from decode)
```

### 4.1 Blocks

| Module | Responsibility | Key parameters |
|---|---|---|
| `sv32_pkg.sv` | PTE/satp/VA typedefs, cause codes, permission-check function | — |
| `sv32_tlb.sv` | Fully-assoc TLB: tag = {VPN, ASID, superpage, global}, data = {PPN, perms, A, D}; lookup, fill, flush (all / by VA / by ASID / VA+ASID) | `ENTRIES`, `REPL` (round-robin / pseudo-LRU) |
| `sv32_ptw.sv` | 2-level walker FSM: fetch L1 PTE → leaf? → fetch L0 PTE → leaf? → return; detects invalid/misaligned-superpage/reserved (W without R)/A,D faults | `PA_W` |
| `sv32_ptw_arb.sv` | I vs. D request arbitration, one walk at a time, D-priority or oldest-first (parameter) | `ARB_MODE` |
| `sv32_perm.sv` | Permission check: R/W/X, U/S, `SUM`, `MXR`, effective privilege incl. `MPRV` | — |
| `sv32_mmu_top.sv` | Wraps ITLB + DTLB + PTW + arb; clean valid/ready-style interface to the core | `I_ENTRIES`, `D_ENTRIES` |
| core changes | `csr_file.sv` S-mode CSRs, trap delegation, `sret`, `sfence.vma` decode, stall/flush hooks | — |

### 4.2 Translation rules implemented (Sv32)

- VA = `{VPN1[31:22], VPN0[21:12], offset[11:0]}`.
- PTE = `{PPN1[31:20], PPN0[19:10], RSW[9:8], D[7], A[6], G[5], U[4], X[3], W[2], R[1], V[0]}`.
- Walk: `a = satp.PPN*4096`; level 1 then level 0; leaf if `R|X`; pointer if `R=X=0`; fault if `V=0`, or `R=0 & W=1`, or non-leaf at level 0.
- Level-1 leaf with `PPN0 != 0` ⇒ misaligned superpage ⇒ page fault.
- `satp = {MODE[31], ASID[30:22], PPN[21:0]}`; MODE=0 ⇒ bare (translation off).
- Translation applies to U/S mode, and to M-mode only for loads/stores when `mstatus.MPRV=1` (uses `MPP`).

### 4.3 Privileged subset (freeze list)

| Area | Items |
|---|---|
| Machine | `mstatus` (SIE, MIE, SPIE, MPIE, SPP, MPP, MPRV, SUM, MXR), `medeleg`, `mideleg`, `mepc`, `mcause`, `mtval`, `mtvec`, `mret` |
| Supervisor | `sstatus` (view of mstatus), `stvec`, `sepc`, `scause`, `stval`, `sscratch`, `satp`, `sret`, `sfence.vma` |
| Traps | ecall from U/S/M, illegal instruction, instr/load/store page fault (12/13/15), delegation to S via `medeleg` |
| Not included | `sip/sie` interrupts (no interrupt controller in scope), counters access control (`scounteren`) — document as limitation |

---

## 5. Verification strategy (four layers + mutation)

| Layer | What | Where |
|---|---|---|
| **L1 Lockstep vs. Spike** | Whole-core: random + directed programs, paging on, compare PC/reg/CSR/trap trace | Existing harness extended (`run_lockstep_pipeline.sh`), new `sw/test/mmu/` |
| **L2 Block-level random** | cocotb/PyUVM drives `sv32_mmu_top` standalone with a **Python Sv32 golden model** (page-table generator + translate function); `pyvsc` coverage | `tb/pyuvm/` |
| **L3 Formal** | SymbiYosys BMC + k-induction on `sv32_tlb` (2–4 entries), `sv32_ptw` FSM (abstract memory), `sv32_perm` | `formal/` |
| **L4 Mutation** | MCY on `sv32_ptw`, `sv32_tlb`, `sv32_perm` + 12 hand-planted RTL bugs | `verif/mutation/` |

### 5.1 Golden-model rule
The Python model is checked against **Spike first** (feed same page tables, compare translation results via small bare-metal probe programs). Only then is it trusted as the oracle for L2. Don't trust an oracle you haven't cross-checked.

### 5.2 Coverage model (`pyvsc`, target 100%)
- Walk outcome × level: `{L1 leaf (superpage), L0 leaf, invalid L1, invalid L0, misaligned superpage, reserved W-no-R, non-leaf at L0}`.
- Permission cross: `{R,W,X}` × `{U-page, S-page}` × `{priv U,S}` × `{SUM 0/1}` × `{MXR 0/1}` × `{access type}`.
- A/D cross: `{A=0,1}` × `{D=0,1}` × `{load, store, fetch}`.
- TLB: `{hit, miss}` × `{superpage, 4K}` × `{ASID match / mismatch / global}`; replacement when full; every `sfence.vma` form × `{TLB empty / partial / full}`.
- Verilator `--coverage-line --coverage-toggle --coverage-fsm` on PTW and trap FSM (target 100% FSM arcs).

### 5.3 Formal properties (first 12)
1. `a_tlb_no_dup`: no two valid entries match the same (VPN, ASID) simultaneously (non-superpage vs. superpage overlap handled explicitly).
2. `a_tlb_hit_correct`: a hit returns the PPN/perms that were filled for that tag (with a symbolic tracked entry).
3. `a_tlb_flush_complete`: after `sfence.vma` of a form, no matching entry can hit.
4. `a_tlb_no_hit_after_asid_change`: entries with different ASID never hit unless global.
5. `a_ptw_one_walk`: at most one walk in flight; request→response always eventually returns (bounded-liveness `cover` + `assert` with timeout bound).
6. `a_ptw_max_two_reads`: a walk issues ≤ 2 memory reads.
7. `a_ptw_fault_codes`: every fault returns exactly the cause matching the access type (12/13/15).
8. `a_ptw_misaligned_super`: L1 leaf with `PPN0 != 0` always faults.
9. `a_ptw_no_fill_on_fault`: faulting walk never writes the TLB.
10. `a_perm_matches_spec`: `sv32_perm` equals a direct transcription of the privileged-spec check (exhaustive over all inputs — small enough).
11. `a_arb_no_starve_bounded`: neither I nor D requester waits more than N cycles under continuous contention.
12. `a_sfence_blocks_stale`: no translation issued in the cycle after `sfence.vma` uses a pre-flush entry.

Every assert gets companion `cover`s (walk-hit L1 leaf, walk-hit L0 leaf, fault each type, TLB-full replace, sfence each form) to rule out vacuous proofs.

### 5.4 Hand-planted mutants (12)
1. Skip A-bit check on fetch · 2. Skip D-bit check on store · 3. Ignore `SUM` · 4. Ignore `MXR` · 5. Superpage alignment check removed · 6. `sfence.vma` ignores ASID · 7. ASID compare drops top bit · 8. Global bit ignored · 9. PTW fills TLB on fault · 10. Wrong cause for store fault (13 instead of 15) · 11. Walk uses `satp.PPN` from stale value after write · 12. `MPRV` ignored for loads.
Each must be killed by a **named** assertion, lockstep diff, or scoreboard check; record which in `docs/results/mutation_report.md`.

---

## 6. Software plan (bare-metal C + asm)

Directory `sw/mmu/`:

| File | Purpose |
|---|---|
| `crt0_mmu.S` | M-mode boot, set `medeleg`, drop to S-mode via `mret` |
| `pt_build.c` | Builds Sv32 tables in C (static L1 table + on-demand L0 tables), identity-maps code/UART/stack |
| `link_mmu.ld` | Page-aligned sections, reserved region for page tables (reuse your `.bss` `ALIGN(4)` lesson) |
| `trap_s.S`, `trap_s.c` | S-mode trap handler: decode `scause`/`stval`, map page or kill, `sret` |
| `tests/*.c` | Directed tests (list below) |
| `demo_demand_paging.c` | Touch unmapped page → fault → handler maps it → retry succeeds → UART log |

**Directed test list (≥ 40, group names):**
`t_sv32_identity`, `t_sv32_remap_4k`, `t_sv32_superpage_4m`, `t_sv32_super_misaligned_fault`, `t_perm_{r,w,x}_{u,s}`, `t_sum_on_off`, `t_mxr_on_off`, `t_ad_fault_load/store/fetch`, `t_invalid_l1`, `t_invalid_l0`, `t_reserved_wnr`, `t_asid_isolation`, `t_global_pages`, `t_sfence_{all,va,asid,va_asid}`, `t_stale_tlb_without_sfence`, `t_mprv_loadstore`, `t_ifetch_fault_recovery`, `t_store_fault_recovery`, `t_nested_fault_in_handler`, `t_satp_write_then_fetch`, `t_ptw_during_muldiv_stall`, `t_fault_in_branch_shadow`.

**Why the last three matter:** they hit your own known hazard areas (muldiv stalls, flush timing) and are the source of your best "bug war stories".

---

## 7. Week-by-week plan

| Week | Scope | Tag / demoable artifact | Cut-line if behind |
|---|---|---|---|
| **Day 0–2** | Core audit (§3), decisions D1–D3, tool smoke test (§12 gate), repo skeleton, Python Sv32 model v0, Spike-vs-model cross-check on 5 hand-built tables | `v0.0-audit` — `audit_core.md`, ADRs, green smoke test | Never skip; this is the plan's foundation |
| **Week 1** | Spec freeze (`docs/arch_spec.md`), `sv32_pkg`, `sv32_perm`, `sv32_tlb`, `sv32_ptw` standalone with simple memory model; lint-clean; directed standalone sim | `v0.1-blocks` — blocks pass directed standalone sim vs. Python model | Fix TLB to fully-assoc round-robin only; drop pseudo-LRU |
| **Week 2 (MVP)** | Formal: `sv32_perm` exhaustive, TLB invariants, PTW FSM k-induction; cocotb random vs. model (1,000 tables); GitHub Actions CI green | `v0.2-mvp-formal` — **already resume-ready**: proven TLB/PTW + CI + waveforms | Prove TLB at 2 entries only; PTW with abstract memory |
| **Week 3** | Core retrofit **without translation**: S-mode CSRs, `medeleg`, `sret`, `satp` storage, `sfence.vma` decode, privilege tracking; lockstep vs. Spike on privilege/trap tests (paging still off) | `v0.3-smode` — existing 92/92 suite still green + new privilege tests pass vs. Spike | Drop `mideleg`/interrupt delegation; keep exception delegation only |
| **Week 4 (Headline)** | Hook ITLB/DTLB/PTW into pipeline (D1/D2), precise page faults, PTW arbitration/stalls, `sfence.vma` flush; bare-metal tests run in lockstep with paging **on** | `v0.4-paging-lockstep` — **best artifact**: C paging demo + lockstep PASS on paging tests, waveform of miss→walk→fill→retry | Fetch-side first (ITLB+PTW), DTLB second; if DTLB slips, ship I-side + D identity-only and document |
| **Week 5** | Verification closure: PyUVM env + `pyvsc` 100% cov, random program+page-table lockstep (≥5 seeds), top-level BMC on integration FSM, MCY + 12 planted mutants; re-enable fusion (`FUSION_EN=1`) after §9 proof | `v0.5-verif-closure` — scorecard table filled with measured data | MCY capped at 200 sampled mutants; keep all 12 planted |
| **Week 6** | Vivado: synth + P&R of core+MMU, constraints, STA closure, TLB-size sweep (utilization, Fmax, CPI vs. entries on Embench/CoreMark under paging); on-board demo if hardware available; 75 s demo video | `v0.6-fpga-sweep` — `fpga_sta.md`, `tlb_sweep.png`, video | If Fmax misses: register TLB output (1 extra stage) or cut `D_ENTRIES` to 4; if no board, ship sim-ILA-style waveforms + synthesized/timed report |
| **Week 7** | README (results-first), write-up, resume bullets, outreach launch, tag `v1.0-release` | `v1.0-release` | Drop optional extras (ASIC synth CI) |

**Weekly routine:** Sunday annotated tag + 4-line log: (1) milestone + measured metric, (2) one visual, (3) one root-caused bug, (4) next target. Work on `feat/wN-*` branches, merge only on green CI; never overwrite run directories — copy to `fpga/runs/run_YYYYMMDD_vN/`.

---

## 8. Integration details that will bite you

| Topic | Plan |
|---|---|
| **IF miss stall** | ITLB miss freezes IF (`stall_pc_ifid`) only; instructions already ahead drain normally. PTW result fills ITLB, fetch retries. |
| **PTW using dmem port** | PTW has lowest priority when MEM is committing a load/store; MEM-stage DTLB miss has priority over ITLB miss (parameterizable). Walk requests a memory slot and stalls the requesting stage; never injects into a flushing stage. |
| **Precise faults** | Instruction page fault: tag the instruction in IF/ID with `fault_valid`, take trap when it reaches commit (not at fetch). Load/store fault: trap in MEM with `mepc`/`sepc` = faulting instruction PC, `stval` = faulting VA. Reuse your existing flush path. |
| **`satp` write** | Treat as serializing: flush IF/ID, ID/EX so the next fetch uses the new mode. Document that software needs `sfence.vma` too (spec) and test the *without* case. |
| **`sfence.vma`** | Decode in ID, perform flush at commit; flush ITLB + DTLB per form, flush pipeline behind it. |
| **MPRV** | Affects only the DTLB effective privilege; ITLB unaffected. |
| **Multiply/divide stalls** | Test PTW completion while `muldiv_active` stall is held; `stall_memwb` asymmetry (forwarding must stay live) is a known gotcha from your Stage 5 work. |
| **Memory map** | Keep UART and low memory identity-mapped in tests; remember the UART-write-corrupts-`mem[0..3]` quirk (harmless unless a test returns to reset vector). |

---

## 9. Fusion interaction (do not skip)

Idiom5 fuses `ADD/ADDI` + zero-offset `LW` and defers the ADD writeback through `pend2`. With the MMU:
- The fused `LW` can take a **load page fault**. The ADD result must already be architecturally visible (it's older), and nothing from the faulting load may commit.
- A PTW stall while `pend2_active` is the exact kind of overlap that caused your earlier deadlock/extra-commit bugs.
- Also: a fused pair must not span a **page boundary** whose second page faults on fetch (idiom detector should only fuse when both instructions are in the same fetch window with a valid translation).

Plan: ship `v0.4`/`v0.5` with `FUSION_EN=0`; add a dedicated formal/directed check `t_fused_load_pagefault` and a lockstep sweep with `FUSION_EN=1`; only then claim fusion+MMU compatibility. If it fails, document "MMU configs run with fusion disabled" — an honest limitation beats a hidden bug.

---

## 10. FPGA / STA plan

- Flow: your existing Vivado flow (Artix-7 `xc7a100tcsg324-1` from your recent runs). The original blueprint assumed a Zedboard; **use whichever device you can actually time and, if you have it, run on.** An on-board run is a bonus, not a requirement; synthesized + post-route timing is mandatory.
- **Memory-pressure caution:** your 12 GB VM crashed Vivado (`EXCEPTION_ACCESS_VIOLATION` in cross-boundary optimization). Mitigation: synthesize `sv32_mmu_top` out-of-context first, then the core + MMU; use `-jobs 2`; keep TLB sweep points ≤ 16 entries; keep runs in dated directories.
- Constraints: single clock; document period, input/output delays for any board pins.
- Reports committed raw in `docs/reports/`: `report_timing_summary`, `report_utilization`, `report_power` (optional).
- **Critical-path expectation:** TLB CAM compare + permission check + PA mux. If it fails, options in order: register the TLB output; split lookup/permission over two cycles; reduce `ENTRIES`.
- **TLB sweep** (signal #7 on your resume): `ENTRIES ∈ {2,4,8,16}` for DTLB × `{2,4,8}` ITLB → LUT/FF, Fmax, TLB miss rate, cycles per Embench benchmark (reuse `sw/bench/` harness with page tables; compare identity 4 KiB vs. 4 MiB superpage mapping).
- Cycles come from simulation; Fmax/area from Vivado. Don't mix them in one claim.

---

## 11. Evidence artifacts

| File | Content |
|---|---|
| `docs/results/verif_summary.md` | Directed pass/total, lockstep programs, seeds, coverage %, formal depths/status |
| `docs/results/mutation_report.md` | MCY totals + 12-row planted-bug matrix with killer named |
| `docs/results/tlb_sweep.png` | Entries vs. Fmax / LUT / miss rate / cycles |
| `docs/results/fpga_sta.md` + `docs/reports/*.rpt` | Utilization, WNS/WHS, critical path |
| `docs/waves/*.png` | 4 annotated waveforms: ITLB miss→walk→fill; superpage hit; store page fault → S-handler → retry; `sfence.vma` flush |
| `docs/arch_spec.md`, `docs/audit_core.md`, `docs/decisions/` | Spec, core audit, ADRs |
| README | Results-first scorecard above the fold, demo video/GIF, 3 bug war stories, repro command, honest limitations |

### Repo layout

```
rv32_sv32_mmu/
├── rtl/pkg/            sv32_pkg.sv
├── rtl/mmu/            sv32_tlb.sv sv32_ptw.sv sv32_ptw_arb.sv sv32_perm.sv sv32_mmu_top.sv
├── rtl/core_patches/   (diffs/notes for csr_file, core_top_pipelined, decoder)
├── sva/                tlb_sva.sv ptw_sva.sv perm_sva.sv mmu_bind.sv
├── formal/             *.sby (tlb, ptw, perm, arb, top_bmc)
├── model/              sv32_model.py (golden Python model), pt_gen.py
├── tb/pyuvm/           env, agents (cpu-side req, mem model, csr/sfence), scoreboard, coverage.py
├── tb/lockstep/        harness extensions, spike config, random program+PT generator
├── verif/mutation/     config.mcy, run_mcy.sh, planted_mutants.py
├── sw/mmu/             crt0_mmu.S, pt_build.c, trap_s.*, tests/, demo_demand_paging.c, link_mmu.ld
├── fpga/               tcl/build_batch.tcl, xdc/, runs/ (immutable dated dirs)
├── docs/               arch_spec.md audit_core.md decisions/ results/ reports/ waves/
├── env/versions.env    pinned tool versions
└── .github/workflows/ci.yml
```
License: Apache-2.0. Pin exact tool versions (Verilator, OSS CAD Suite, cocotb/pyuvm/pyvsc, Vivado, Spike commit).

---

## 12. Risk register & Day-0/1 go/no-go

| # | Risk | Prob. | Impact | Early warning | Mitigation |
|---|---|---|---|---|---|
| 1 | S-mode/trap retrofit bigger than expected | High | High | Week-3 privilege tests keep failing | Freeze minimal subset; exception delegation only; no interrupts |
| 2 | Spike config doesn't match Svade / your ISA string | Med | High | First A=0 test diverges | Check in Day 0; if Spike updates A/D in hardware, either use pre-set A/D pages in tests or compare only fault-free cases and use the Python model for fault tests |
| 3 | PTW + pipeline stall deadlock (like your earlier `pend2` deadlock) | High | High | Lockstep hangs, no commits | Per-cycle tap trace early; `FUSION_EN=0` first; formal liveness on arb + stall FSM |
| 4 | Formal state explosion on TLB | Med | Med | `sby` > 10 min | 2-entry TLB, 4-bit data abstraction, prove blocks separately |
| 5 | Critical path blows through target | Med | Med | WNS < 0 on first P&R | Register TLB output; reduce entries |
| 6 | Vivado crash on 12 GB VM | Med | Med | Access violation in synth | OOC synth, `-jobs 2`, smaller sweep points |
| 7 | Stale build binary confuses results | Med | High | Results don't change after RTL edit | Your own rule: wipe `obj_dir_*`, `md5sum`-diff final sim binary before trusting a run |
| 8 | Scope creep (Sv39, PMP, interrupts, H-ext) | High | High | Week 3 ends with broken baseline | Frozen scope (§2); list under limitations |

**Go/No-Go gate (Day 0–2, before real RTL):**
1. Core audit done; D1–D3 recorded.
2. Spike runs a hand-written Sv32 probe (identity map + 1 remap + 1 fault) and your Python model reproduces its results.
3. Tool smoke test: Verilator lint, one cocotb test, one SymbiYosys `prove` run, `mcy --help`, one Vivado batch synth of a trivial block.
**Pass:** all green. **If Spike/ISA mismatch is unfixable:** keep lockstep for non-paging privilege tests, and verify translation via model + standalone PyUVM + C self-checks (document it).

---

## 13. Resume bullets (fill `[X]` only from measured logs)

- Designed and implemented a parameterized **RISC-V Sv32 MMU** in SystemVerilog (split fully-associative I/D TLBs, 4 MiB superpages, ASID/global, 2-level hardware page-table walker, `sfence.vma`) and integrated it into a **pipelined RV32IM core** with **M/S/U privilege**, trap delegation and precise page faults.
- Verified translation in **lockstep against Spike** across **[X] directed and [X] random program/page-table pairs** with 0 divergences; built a **cocotb/PyUVM** environment with a cross-checked Python Sv32 golden model reaching **[X]% functional coverage**.
- Proved **[X] TLB/PTW/permission properties** with **SymbiYosys** (BMC depth [X], k-induction) plus reachability covers; validated suite strength with **MCY ([X]% killed)** and a **12-fault planted-bug campaign (12/12 caught)**.
- Closed **Vivado timing** at **[X] MHz** (WNS +[X] ns, [X] LUTs / [X] FFs) and swept TLB size (2–16 entries) to quantify **[X]% cycle reduction** on Embench/CoreMark under paging.
- Wrote **bare-metal C** that enables paging, handles instruction/load/store page faults in S-mode, and demand-maps pages on the custom core, with automated CI and one-command reproduction.

### Interview questions to prepare (answer from your own waveforms)
1. Walk through an Sv32 translation for a 4 MiB superpage vs. 4 KiB page. 2. Why is a misaligned superpage a fault? 3. Why Svade instead of hardware A/D, and what changes to support the other? 4. How do you keep a page fault precise in a pipeline with a multi-cycle PTW? 5. What does `sfence.vma rs1,rs2` flush in each of the four forms, and what breaks if ASID is ignored? 6. What is `MPRV` and when does your ITLB ignore it? 7. How does `SUM`/`MXR` change permission checks? 8. TLB replacement policy trade-offs and what you measured. 9. How did you prove the PTW terminates? 10. How did fusion interact with page faults, and what did you do about it? 11. Critical path in your lookup and how you'd fix it for ASIC. 12. How would this change for Sv39 and for a hypervisor (two-stage)?

---

## 14. If you only have 3 weeks

| Week | Scope | Deliverable |
|---|---|---|
| 1 | Day-0 audit, Python model, `sv32_tlb` + `sv32_ptw` + `sv32_perm`, directed sim vs. model | Blocks pass standalone |
| 2 | Formal (TLB + PTW + perm), cocotb random, CI; S-mode retrofit (exceptions only), ITLB + PTW integration, identity/remap C test in lockstep | Proven blocks + instruction-side paging |
| 3 | DTLB integration, page-fault recovery demo, Vivado STA + utilization, README + 60 s video | Shipped v1.0 (drop PyUVM coverage, MCY → 6 planted mutants) |

---

## 15. Day-1 checklist

1. `git init rv32_sv32_mmu`, create the §11 tree, Apache-2.0 `LICENSE`, branch `feat/w0-audit`.
2. Read your RTL for the §3 audit questions; write `docs/audit_core.md`.
3. Pin tool versions in `env/versions.env` (Verilator, OSS CAD Suite, Python venv: cocotb, pyuvm, pyvsc, Spike commit, Vivado).
4. Write `model/sv32_model.py` (translate + permission check + fault causes) and `model/pt_gen.py`.
5. Hand-write 3 bare-metal Sv32 probes, run them in Spike, confirm the model matches. (Gate item 2.)
6. Run the tool smoke test (gate item 3).
7. Record D1–D3 in `docs/decisions/`, write `docs/arch_spec.md` v0.1 (§2 + §4), tag `v0.0-audit`.
8. Start Week 1 with `sv32_pkg.sv` and `sv32_perm.sv` (smallest, exhaustively provable block first).

---

## 16. Reading list

1. RISC-V Privileged Architecture spec — Sv32 chapter, `satp`, `sfence.vma`, trap delegation (`riscv/riscv-isa-manual`).
2. Spike source (`riscv-isa-sim`) — `mmu.cc`/`mmu.h` for the exact walk and A/D behavior to match.
3. `riscv-tests` — `isa/rv32si` and virtual-memory tests as reference directed tests.
4. SymbiYosys reference manual + ZipCPU formal tutorials (k-induction, covers, anti-vacuity).
5. YosysHQ MCY repository.
6. Your own Stage 5/6/7 methodology notes (clean rebuilds, binary `md5sum` check, per-cycle traces for hangs).
