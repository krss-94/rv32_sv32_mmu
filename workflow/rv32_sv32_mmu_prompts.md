# `rv32_sv32_mmu` — Full Prompt Pack

Copy-paste prompts to build the whole project **one block per chat**, the same way you run Klink: preamble + one block prompt + the files it lists.

## How to use

1. New chat → paste **§1 MASTER PREAMBLE** → paste **one block prompt from §3** → attach the files that block lists.
2. Every block ends by updating `HANDOFF.md` and `NEXT_PROMPT.md` (§2) and delivering a zip. Next chat: upload that zip + `HANDOFF.md`, paste preamble + next block.
3. Big blocks are pre-split (8a/8b, 9a/9b/9c...). If a block still feels big, add the line: **"Do HALF of this block only, say which half."**
4. Use the **§4 utility prompts** when something breaks, instead of improvising.
5. Files referenced: `rv32_sv32_mmu_roadmap.md` (scope/scorecard) and `rv32_sv32_mmu_full_guide.md` (phases, tutorials, code skeletons). Attach whichever the block says.

Order: B0 → B1 → B2 → B3 → B4 → B5 → B6 → B7 (**MVP tag**) → B8a → B8b → B9a → B9b → B9c → B10a → B10b → B10c → B11a → B11b → B11c → B12 → B13a → B13b → B14.

---

## 1. MASTER PREAMBLE (paste at the top of every chat)

````text
You are my senior CPU-RTL and verification engineer pair-programming on the project `rv32_sv32_mmu`:
a parameterized RISC-V Sv32 MMU (split fully-associative I/D TLBs, 2-level hardware page-table walker,
ASID, 4 MiB superpages, sfence.vma, Svade A/D handling) integrated into my existing pipelined RV32IM
core (~/ooo), verified in lockstep against Spike with paging ON, formally proven (SymbiYosys),
mutation-tested, timed in Vivado, and demonstrated with bare-metal C (paging, page-fault recovery,
demand mapping). I am a B.E. ECE student; the goal is a recruiter-grade public repo.

SCOPE (frozen, do not reopen): Sv32 only; M/S/U privilege; minimal S-mode CSR subset
(sstatus view, stvec, sscratch, sepc, scause, stval, satp, medeleg; sret, sfence.vma); page faults
12/13/15; Svade (hardware faults on A=0, or D=0 on store; software sets bits); PA width is a
parameter PA_W (default 32). Rule D4: an A/D-only permission failure on a TLB hit invalidates that
entry and re-walks. OUT OF SCOPE: Sv39, H-ext, PMP, hardware A/D update, A-extension, interrupts
delegation, multi-core, misaligned cross-page accesses.

MY ENVIRONMENT (verify against HANDOFF.md before assuming; it may have changed):
- Core: ~/ooo on an Ubuntu 24.04 aarch64 VM. Pipelined RV32IM (core_top_pipelined.sv), csr_file.sv,
  decoder.sv, 5 configs (A_baseline, B_fusion_only, C_isol_only, D_proposed, D_isol_scope_ablation),
  FUSION_EN fusion idioms 1-5 with pend2 deferred writeback. Lockstep vs Spike via
  run_lockstep_pipeline.sh (last known 92/92 pass). Toolchain /opt/riscv riscv32-unknown-elf-gcc
  with flags -march=rv32im_zicsr -mabi=ilp32, no libc (own miniprintf/ministring/crt0).
- Known gotchas: ld segfault fixed by linking with -fuse-ld=lld; after any build_pipeline.sh run,
  md5sum-diff the final sim binary against the one the harness executes; UART writes alias mem[0..3];
  dmem path supports full-word stores only; per-cycle stderr trace must go to /dev/null unless
  debugging a specific window; .bss must be word-aligned; always -fno-builtin.
- FPGA: Vivado (Artix-7 xc7a100tcsg324-1) on a Windows box in a ~12 GB VM; it has crashed with
  EXCEPTION_ACCESS_VIOLATION in "Cross Boundary and Area Optimization" -> synthesize out-of-context,
  small jobs, one run at a time.
- Verification tools: Verilator 5.x, cocotb 2.0, pyuvm, pyvsc, OSS CAD Suite (Yosys, SymbiYosys, MCY),
  Spike with --priv=msu, Python 3.12.

REPO LAYOUT (create/extend; never invent a different one):
rtl/pkg/sv32_pkg.sv; rtl/mmu/{sv32_perm,sv32_tlb,sv32_ptw,sv32_ptw_arb,sv32_mmu_top}.sv;
rtl/core_patches/; sva/; formal/*.sby (+ wrappers); model/{sv32_model,pt_gen}.py;
tb/pyuvm/; tb/lockstep/; verif/mutation/; sw/mmu/{crt0_mmu.S,pt_build.c,trap_s.S,trap_s.c,link_mmu.ld,tests/};
fpga/{tcl,xdc,runs}/; docs/{arch_spec.md,audit_core.md,decisions/,results/,reports/,waves/};
env/versions.env; .github/workflows/ci.yml; Makefile.

DESIGN DECISIONS: D1 DTLB lookup in MEM from the registered EX/MEM address; D2 ITLB lookup in IF,
miss stalls IF only; D3 build/verify with FUSION_EN=0 until block B11c; D4 as above.
(If the audit block recorded different decisions in docs/decisions/, those win.)

NON-NEGOTIABLE RULES
1. Original code only. Write everything yourself; do not paste from other repos.
2. Evidence over assertion: never say "works/passes/verified" unless you ran it and show the command
   and the real output. Say plainly what is VERIFIED vs NOT RUN vs ASSUMED.
3. No invented numbers. Every LUT/Fmax/coverage/kill figure must come from a log I can see.
4. Read the files I attach in full before editing; do not skim. Do not touch files outside this block's
   list unless you tell me why first.
5. Clean-before-trust: wipe obj_dir*/sim_* before any run I am meant to trust; md5sum the binary that
   actually runs; zero Verilator errors, and list any warnings.
6. Backups: before editing an existing RTL/harness file, keep a .bak_<block> copy.
7. Keep scope frozen. If something seems missing from scope, list it under "Honest limitations" instead.
8. Formal: every assert gets companion covers; no vacuous proofs; if induction does not close, say so
   and report the bounded depth honestly.
9. One block per chat. Present the zip and HANDOFF.md BEFORE running long tests, then run tests and
   report. One short line before each long step.
10. FINAL REPLY FORMAT (nothing else): "Block <ID> done" + the zip via present_files + ONE honest line
    on anything untested or uncertain.

DELIVERABLE EVERY BLOCK: <block-id>.zip containing changed/new files with their repo paths,
updated HANDOFF.md (§2 template), and NEXT_PROMPT.md naming the exact next block.
````

---

## 2. HANDOFF PROTOCOL

### 2.1 `HANDOFF.md` template (the assistant fills this every block)

````text
# HANDOFF — rv32_sv32_mmu

## FAST START (read this section only at the start of the next block)
- Current block done: <ID>   Next block: <ID>
- Repo state tag: <vX.Y or none>
- One-command setup: <command>
- One-command check for this block: <command>  -> expected output: <line>
- Active decisions: D1=<..> D2=<..> D3=<..> D4=<..>  (ADR files: docs/decisions/...)
- FUSION_EN status: <0 or 1> ; core regression baseline: <e.g. 92/92 lockstep>
- Tool versions in use: <from env/versions.env>

## STATUS TABLE
| Block | Status | Evidence file/log | Notes |
|---|---|---|---|

## VERIFIED vs NOT VERIFIED (be strict)
- Verified (command + result): ...
- Not run: ...
- Assumed: ...

## OPEN BUGS / TODO (with file:line and last known symptom)

## MEASURED NUMBERS (only from logs; each with the log path)

## KNOWN GOTCHAS FOR THE NEXT BLOCK
````

### 2.2 `NEXT_PROMPT.md` template

````text
Next block: <ID> — <title>
Attach: <exact files/zips to upload>
Paste: MASTER PREAMBLE + block <ID> prompt from rv32_sv32_mmu_prompts.md
Reminder of rules that bit us last time: <list>
Pre-flight check to run first: <command>
````

---

## 3. BLOCK PROMPTS

> Each block below is **self-contained**. Paste after the preamble. Replace `<...>` only where marked.

---

### B0 — Setup, core audit, go/no-go

````text
BLOCK B0 — Setup, core audit, tool smoke test.
ATTACH: the current ~/ooo snapshot as a zip (rtl/, sw/, harness/, sim/*.sh, docs/roadmap files),
rv32_sv32_mmu_roadmap.md, rv32_sv32_mmu_full_guide.md.

TASK
1. Create the repo skeleton (tree from the preamble), Apache-2.0 LICENSE, .gitignore, empty Makefile
   with the targets lint, formal, sim, lockstep, cov, mutate_quick, all, clean (stubs that print TODO).
2. CORE AUDIT: read the attached RTL in full and write docs/audit_core.md answering, with file+line refs:
   a) Does csr_file.sv track a privilege level? Which mstatus bits exist? Is there mret? medeleg? sret?
   b) How exactly are traps taken today (which signals flush, which stall), and where is the commit point?
   c) IF stage: is imem read combinational from pc or registered? What is the fetch latency?
   d) MEM stage: where is the effective address computed vs used; is dmem read combinational or
      registered; is there any free dmem port slot for a walker?
   e) Where do fusion idioms 1-5 and pend2 interact with stall_pc_ifid / flush_ex / stall_memwb?
      List every place a page fault in IF or MEM could collide with pend2.
   f) Which instructions are decoded as SYSTEM today; what would sret / sfence.vma require?
   g) Estimated effort (small/medium/large) per retrofit item, with reasons.
3. Write ADRs docs/decisions/D1..D4.md (one page each: context, options, decision, consequences). If the
   audit shows D1 or D2 as written is unworkable, propose the alternative and explain; do not silently
   change it.
4. Pin tool versions into env/versions.env by RUNNING each --version command (verilator, yosys, sby,
   mcy, python, cocotb, pyuvm, pyvsc, spike, riscv32-unknown-elf-gcc).
5. Write 3 tiny bare-metal Sv32 probe programs under sw/probe/ (identity map; one 4 KiB remap;
   one invalid-PTE fault) in assembly or C that print results via the existing UART convention, plus a
   script to run them under Spike with --priv=msu and show the log.
6. TOOL SMOKE TEST (all must be real runs): verilator --lint-only on a 20-line module; one cocotb test;
   one sby prove run on a tiny counter property; mcy --help. If the SymbiYosys parser fails on
   packages/structs/enums, test yosys-slang and report which frontend works.
RULES: do not modify any RTL in this block. Report honestly which of the tools are missing.
ACCEPTANCE: audit_core.md complete; ADRs written; versions file generated from real output; probes run
in Spike; smoke test output pasted into HANDOFF.md. Tag suggestion: v0.0-audit.
````

---

### B1 — Spec freeze, Python golden model, Spike cross-check

````text
BLOCK B1 — Spec + Python golden model + Spike cross-check.
ATTACH: B0 zip, HANDOFF.md, rv32_sv32_mmu_full_guide.md (read T8 and §1.4).

TASK
1. Write docs/arch_spec.md v1.0: scope, VA/PTE/satp bit layouts, translation algorithm, fault rules,
   permission rules (U/S, SUM, MXR, MPRV effective privilege), Svade + D4, sfence.vma semantics for the 4
   forms (state explicitly whether you over-flush globals when rs2 != x0 and why that is legal), PA_W
   behaviour, interface timing of sv32_mmu_top as ASCII timing diagrams, parameter list.
2. Implement model/sv32_model.py (walk, perm_ok, translate) and model/pt_gen.py (sparse random tables:
   4K/4M/invalid/non-leaf-at-L0/misaligned super/W-without-R/random A,D,U,G, multiple ASIDs).
   Write them yourself following the spec; the guide's code is a reference for behaviour only.
3. Write model unit tests (pytest) covering every fault type and the worked example VA 0x00403ABC with
   table at PA 0x80010000 -> PA 0x80200ABC.
4. tb/lockstep/model_vs_spike.py: generates a bare-metal program (assembly+C) that builds the same
   random tables, touches N random VAs in S/U mode, records result-or-scause/stval into a UART log, and
   a comparison script versus the model. Run >=1,000 random cases under Spike.
5. Report every model-vs-Spike disagreement: classify as model bug / Spike config (esp. A/D handling,
   svade vs hardware update) / test bug. Fix until 100% agree, or document the config constraint.
RULES: the model is not trusted until Spike agrees. Show the actual pass count.
ACCEPTANCE: spec file; pytest green; 1,000/1,000 model==Spike (or documented exceptions with reasons).
````

---

### B2 — `sv32_pkg` + `sv32_perm`

````text
BLOCK B2 — sv32_pkg.sv and sv32_perm.sv, exhaustive test, formal equality.
ATTACH: B1 zip, HANDOFF.md, full guide (T1.5, T6).

TASK
1. rtl/pkg/sv32_pkg.sv: acc_e, prv_e, cause constants, pte_t (packed 32-bit), satp_t, fault_cause(),
   perm_ok(), only_ad_fail(). Write from the spec. Lint-clean under verilator -Wall.
2. rtl/mmu/sv32_perm.sv: module wrapper (combinational) with outputs ok, ad_only_fail.
3. Exhaustive testbench: all combinations of {PTE flag bits 8} x {acc 3} x {eff priv U,S} x {sum 2}
   x {mxr 2} against a table generated by model/sv32_model.py (emit as a .mem or generated SV file).
   Must print PASS count (expected 8*... combos: state the exact number you enumerate).
4. Formal: formal/perm.sby + perm_formal.sv. Prove sv32_perm equals an INDEPENDENT reference written
   differently (e.g., truth-table style or explicit case on {u,x,w,r}); include covers for each outcome
   class. Run bmc, prove, cover and show output.
5. Parser fallback: if SymbiYosys cannot read the package/struct, use yosys-slang, or produce a flattened
   copy by script (diff-checked in CI) and say which.
ACCEPTANCE: lint clean, exhaustive TB 100%, formal prove PASS + covers hit, results pasted.
````

---

### B3 — `sv32_tlb`

````text
BLOCK B3 — sv32_tlb.sv with directed sim and block-level checks.
ATTACH: B2 zip, HANDOFF.md, full guide (T3.1-T3.3).

TASK
1. rtl/mmu/sv32_tlb.sv: parameter ENTRIES>=2 (power of two preferred), fully associative; entry fields
   {v, super, g, asid, vpn, ppn, u,x,w,r,a,d}; combinational lookup with superpage handling
   (compare vpn[19:10] only; output PPN merges va vpn[9:0]); fill (overwrite existing same-tag entry,
   else round-robin victim); invalidate-by-index (for D4); sfence flush with 4 forms (va_all, asid_all).
   Ports as in the guide but you may improve naming; document final ports in docs/arch_spec.md.
2. Directed SV testbench (self-checking, Verilator --binary --timing --trace-fst): fill/hit/miss,
   superpage hit with different low VPN bits, ASID mismatch miss, global hit across ASIDs, replacement
   wrap, each sfence form, invalidate-by-index, fill-existing-no-duplicate.
3. Add a random block test in Python/cocotb comparing the TLB against a tiny Python reference TLB
   (same replacement policy) for 10,000 random operations.
4. Waveform PNGs for: superpage hit, sfence flush, replacement wrap (docs/waves/).
RULES: state clearly how simultaneous sf_v and fill_v are handled and what the core must guarantee.
ACCEPTANCE: lint clean; directed PASS; random 10,000 ops 0 mismatches; waves saved.
````

---

### B4 — `sv32_ptw`

````text
BLOCK B4 — sv32_ptw.sv (walker FSM) with memory-model tests.
ATTACH: B3 zip, HANDOFF.md, full guide (T2, T3.4, T7.1).

TASK
1. rtl/mmu/sv32_ptw.sv: states IDLE, REQ1, WAIT1, REQ0, WAIT0, RESP; kill from any state; outputs
   resp_valid (1-cycle pulse, suppressed by kill), resp_fault, resp_super, resp_pte. Structural faults only:
   V=0, R=0&W=1, level-1 leaf with PPN0!=0, non-leaf at level 0. 34-bit memory address; handshake valid/ready;
   response arrives >=1 cycle after grant; payload stable while valid&&!ready. Write it yourself.
2. cocotb test (cocotb 2.0): memory slave with random grant and 1-3 cycle latency; use model/pt_gen.py
   tables; compare fault/super/pte with model.walk(); assert reads<=2 (count mem handshakes); test kill
   at every FSM state (no response afterwards, returns to IDLE); back-to-back walks.
3. Seeds 101..105, >=2,000 walks per seed. Print seed on failure.
4. Waveform of a 2-read walk, a superpage walk, and a faulting walk.
ACCEPTANCE: 0 mismatches over all seeds; kill test passes; lint clean. Show actual logs.
````

---

### B5 — arbiter + `sv32_mmu_top`

````text
BLOCK B5 — sv32_ptw_arb.sv and sv32_mmu_top.sv.
ATTACH: B4 zip, HANDOFF.md, arch_spec.md, full guide (T3.5, T3.6).

TASK
1. sv32_ptw_arb.sv: one walk at a time, I and D requesters, parameter ARB_MODE (D-priority default;
   oldest-first alternative), bounded wait (document N), requester tag + generation bit so late
   responses after kill are dropped.
2. sv32_mmu_top.sv: ITLB(I_ENTRIES) + DTLB(D_ENTRIES) + walker + arb + perm. Per port: bypass when
   satp.mode==0 or effective privilege==M (data uses MPP when MPRV=1); TLB hit -> perm check -> PA or fault;
   A/D-only failure on hit -> invalidate + re-walk (D4); miss -> walk request, stall requester; walker fault ->
   fault; walker success -> fill, re-run permission check; sfence -> flush by form + kill walker.
   PA_W check: if computed PA has bits above PA_W, report a page fault (document this simplification).
   Core-facing interface exactly as docs/arch_spec.md; update the spec if you refine it.
3. Directed top-level SV testbench with a simple memory model: hit, miss+walk, superpage, each fault kind,
   D4 re-walk after software fixes A/D, I and D contending, sfence mid-walk (no stale fill), satp mode off.
RULES: keep the interface valid/ready-clean: no combinational path from ready to valid.
ACCEPTANCE: lint clean; all directed cases PASS; waves for miss->walk->fill->retry and sfence mid-walk.
````

---

### B6 — Standalone verification (cocotb → PyUVM → coverage)

````text
BLOCK B6 — Random verification of sv32_mmu_top with PyUVM and coverage.
ATTACH: B5 zip, HANDOFF.md, full guide (T7).

TASK
1. PyUVM env in tb/pyuvm/: agents cpu_req_i, cpu_req_d, mem_slave (random latency), ctrl
   (satp/priv/sum/mxr/mprv/sfence); sequences: random-table sweep, hammer-one-page, sfence storm,
   ASID thrash, I/D contention, A/D toggling between accesses (exercises D4).
2. Scoreboard uses model/sv32_model.py translate(); on mismatch print seed, sequence index, VA, table summary.
3. pyvsc covergroups (UCIS/XML out): walk outcome x access; permission cross {acc x prv x sum x mxr};
   A/D cross; TLB {hit/miss x super/4K x asid match/mismatch/global}; replacement-when-full; every sfence
   form x {empty/partial/full}. Report percentages from the real run.
4. Verilator coverage (line+toggle; FSM if the pinned version supports it) merged across seeds.
5. Run seeds 101..105 x >=10,000 translations. If coverage <100%, either add directed sequences to hit the holes
   or explain each as unreachable (with justification).
RULES: check pyuvm/pyvsc API against the installed versions; if an API differs from what you remember, read
the installed package source and adapt.
ACCEPTANCE: 5 seeds, 0 mismatches; coverage table with real numbers; make sim works from a clean checkout.
````

---

### B7 — Formal proofs + CI (**MVP**)

````text
BLOCK B7 — Formal proofs for perm, TLB, PTW, arb + GitHub Actions CI. This produces the MVP tag.
ATTACH: B6 zip, HANDOFF.md, full guide (T5, T6).

TASK
1. Formal wrappers + .sby in formal/: perm (done in B2, re-check), tlb (2 then 4 entries), ptw (abstract
   memory as free inputs with assumptions: response only after grant; payload sizes), arb.
2. Write checks in portable immediate-assertion style with a past-valid flag. Also provide concurrent
   assert-property versions in sva/ (bound via sva/mmu_bind.sv) for Verilator simulation, and state which
   are actually exercised by which tool.
3. Properties (minimum): TLB no duplicate match; hit returns filled data (anyconst tracked entry);
   sfence completeness for each form; ASID isolation; PTW <=2 reads; one walk in flight; fault code
   correctness; misaligned superpage always faults; no TLB fill on faulting walk; kill returns to IDLE with
   no response; arb mutual exclusion + bounded wait; top: no PA output when fault.
4. Every assert has companion covers (L1 leaf walk, L0 leaf walk, each fault, TLB full replace, each sfence
   form, D4 re-walk). Run cover tasks; every cover must reach.
5. Use k-induction (mode prove) where possible; add helper invariants as needed; where only BMC closes, state
   depth and why.
6. CI: .github/workflows/ci.yml running lint, formal (prove+cover), 1-seed sim; pinned versions; badge snippet
   for the README.
7. docs/results/verif_summary.md table: property, tool mode, depth, result, runtime.
RULES: no assume on design outputs; list every assume and justify it.
ACCEPTANCE: make formal green locally; CI definition validated (yaml lint at least; state if not run on GitHub);
all covers reachable. Tag suggestion: v0.2-mvp-formal.
````

---

### B8a — Core retrofit part 1: privilege state and CSRs

````text
BLOCK B8a — Add S/U privilege state and S-mode CSRs to the existing core (paging still OFF).
ATTACH: latest repo zip, ~/ooo snapshot (rtl/, sw/test, harness), audit_core.md, HANDOFF.md, full guide (T9).

TASK (HALF of the core retrofit: state + CSRs only; traps/returns are B8b)
1. Privilege register (2-bit, reset M). Extend csr_file.sv: mstatus fields SIE, SPIE, SPP, MPRV, SUM, MXR (keep
   existing MIE/MPIE/MPP behaviour), sstatus as a masked view of mstatus, stvec, sscratch, sepc, scause, stval,
   satp (store; no effect yet), medeleg (writable bits for causes 2,8,9,12,13,15; bit 11 hardwired 0),
   mideleg read-only 0 (document).
2. CSR access rules: address bits [9:8] minimum privilege; lower privilege -> illegal instruction;
   csrrs/csrrc with rs1=x0 must not write.
3. Do NOT change trap/return behaviour yet. Keep FUSION_EN=0 configs for this work, and keep all five
   configs building.
4. Directed tests in sw/test/stage_smode/: csr read/write masks, sstatus view cannot touch M-only bits,
   illegal CSR access from U/S, satp write/read, medeleg masks.
5. Run the full existing lockstep suite (must remain at its current pass count, e.g. 92/92) AND the new tests
   in lockstep against Spike --priv=msu.
RULES: backup each edited file; clean rebuild; md5sum-check the sim binary; if any previously passing test
breaks, stop and diagnose before continuing.
ACCEPTANCE: old suite unchanged pass count; new CSR tests pass vs Spike; paste results.
````

---

### B8b — Core retrofit part 2: traps, delegation, returns

````text
BLOCK B8b — Trap unit, delegation, sret/mret, sfence.vma decode (paging still OFF).
ATTACH: B8a zip, HANDOFF.md, audit_core.md, full guide (T9.3, T9.4).

TASK
1. Trap entry exactly per the spec pseudocode: if priv != M and medeleg[cause] -> S trap (sepc/scause/stval,
   SPP, SPIE, SIE, priv=S, pc=stvec) else M trap (mepc/mcause/mtval, MPP, MPIE, MIE, priv=M, pc=mtvec).
   Reuse the existing precise-flush path; the faulting instruction must have no architectural effect.
2. sret and mret: sret: priv=SPP?S:U, SIE=SPIE, SPIE=1, SPP=U, pc=sepc. mret: priv=MPP, MIE=MPIE, MPIE=1,
   MPP=U, MPRV cleared when new priv != M.
3. Ecalls from U/S/M (causes 8/9/11); illegal-instruction for sret in U-mode and for sret/mret misuse.
4. Decode sfence.vma (funct7 0001001, rs1, rs2); implement as a no-op now (illegal in U-mode); plumb
   rs1/rs2 and x0-ness to a core-level port named for later use by the MMU.
5. Tests in sw/test/stage_smode/: ecall_{u,s,m}, medeleg-delegated ecall from U to S, sret basic, mret MPP,
   trap from inside S-handler, trap during muldiv stall, trap in branch shadow. Lockstep vs Spike.
6. Re-run ALL existing configs (A..D) and the whole old suite.
RULES: do not touch fusion logic. Show before/after pass counts.
ACCEPTANCE: old suite unchanged; new trap tests pass vs Spike for all configs. Tag suggestion: v0.3-smode.
````

---

### B9a — Pipeline integration: fetch side (ITLB)

````text
BLOCK B9a — ITLB + walker on the instruction fetch path (data side stays identity/bypass).
ATTACH: B8b zip, repo zip with rtl/mmu, HANDOFF.md, audit_core.md, ADRs D1-D3, full guide (Phase 9, §8 of roadmap).

TASK
1. Instantiate the MMU's I-port in IF per D2. Effective privilege for fetch is the real privilege; bypass when
   satp.mode==0 or priv==M.
2. ITLB miss: freeze IF only (existing stall_pc_ifid mechanism), start walk; walker memory port must reach the
   core's data memory with arbitration against MEM-stage accesses (walker never injects when MEM is committing a
   store; document the arbitration in docs/arch_spec.md).
3. Fetch page fault: tag the fetched instruction with fault_valid, cause 12, tval = fetch VA; the trap is taken
   at commit time, not at fetch (an older branch may still redirect). A squashed fetch must never trap.
4. Walker kill on flush/redirect/trap/sfence; generation bit so late responses are ignored.
5. Walker access count and TLB hit/miss counters visible in debug (not architectural).
6. Tests: identity map boot; 4K remapped code page; superpage code; fetch of X=0 page -> cause 12; fetch from
   U page in S-mode -> fault; fetch after satp write (serialization stub: flush after satp write commits);
   jump into unmapped page then handler maps it; branch-shadow fault (older taken branch must suppress trap).
   Lockstep vs Spike with paging on for fetch.
RULES: FUSION_EN=0 only. Keep data side untranslated. Add a per-cycle debug tap (windowed, default off, to
/dev/null) for {pc, itlb hit, walk state, stall/flush}.
ACCEPTANCE: all above tests pass in lockstep; old 92-suite unchanged; waveform of miss->walk->fill->retry.
````

---

### B9b — Pipeline integration: data side (DTLB)

````text
BLOCK B9b — DTLB in MEM, precise load/store page faults, shared walker.
ATTACH: B9a zip, HANDOFF.md, ADRs, full guide.

TASK
1. D-port per D1: translate the registered EX/MEM effective address in MEM; effective privilege = MPRV ? MPP :
   priv; SUM/MXR from mstatus. Hit -> PA to dmem. Miss -> stall MEM until walk completes. Fault -> cause 13/15,
   tval = faulting VA, NO memory side effect (no store, no register writeback from the load).
2. D-priority arbitration with the I-port through the shared walker; bounded wait for fetch (verify with a test
   that hammers data misses while fetch also misses).
3. D4: A/D-only failures on hits invalidate and re-walk.
4. Stall interplay: DTLB miss while muldiv_active, while a branch is resolving, while a pending older store
   exists. Keep forwarding live during stalls as in the existing wb_reg_write_fwd design.
5. Tests: load/store to remapped page; superpage data; R/W/X/U permission matrix (U vs S, SUM, MXR);
   store to D=0 page faults then OS sets D and retry succeeds without sfence (D4); load from A=0; MPRV loads;
   fault in the shadow of a taken branch; fault during muldiv stall; store fault must not modify memory.
   Lockstep vs Spike.
RULES: FUSION_EN=0. Show a trace window of one data miss (cycles, stall/flush, walk state, mem port).
ACCEPTANCE: tests pass in lockstep; old suite unchanged; waveform of data miss->walk->fill->retry.
CUT-LINE: if DTLB cannot close in this chat, deliver a documented partial state and list exact remaining failures.
````

---

### B9c — `satp`/`sfence.vma` serialization, stale-state hazards

````text
BLOCK B9c — satp write serialization, sfence.vma semantics, stale-walk safety.
ATTACH: B9b zip, HANDOFF.md, ADRs.

TASK
1. satp write: after commit, flush IF/ID/EX so subsequent fetch uses the new mode/ASID/root; walker generation++.
2. sfence.vma at commit: flush ITLB/DTLB per the 4 forms, kill walker, flush younger instructions, complete older
   stores before later translations (document how the pipeline already guarantees this, or add the stall).
3. Stale-walk safety: a walk in flight when sfence/satp-write/trap happens must never fill. Add a debug counter
   and an assertion that detects a fill with a mismatching generation.
4. Tests: stale TLB without sfence (expect old translation, matching Spike), sfence per form, ASID switch with and
   without flush, global pages, satp write then immediate fetch from new page, sfence during pending walk,
   page-table store followed by sfence then access.
RULES: every test compared against Spike.
ACCEPTANCE: all pass; old suite unchanged; tag suggestion: v0.4-paging-lockstep.
````

---

### B10a — Software: boot, page tables, S-mode handler

````text
BLOCK B10a — Bare-metal infrastructure under sw/mmu/.
ATTACH: latest repo zip, ~/ooo sw/bench harness (crt0, link scripts, miniprintf), full guide (T10).

TASK (write original code)
1. crt0_mmu.S: M-mode boot (mtvec, medeleg for 8/9/12/13/15, MPP=S, mepc=s_main, sstatus/sscratch setup, clear
   .bss) then mret to S-mode. m_trap reports mcause/mepc/mtval over UART and halts.
2. link_mmu.ld: RAM at 0x80000000/128K, page-aligned .pagetables, demand pool, handler stack, word-aligned .bss.
3. pt_build.c: static L1 + L0 pool; map_4k/map_4m with error returns; boot identity map for RAM (4 MiB superpage)
   and UART page; enable_paging(asid).
4. trap_s.S + trap_s.c: S-trap entry swapping sp with sscratch, saving caller-saved regs, calling s_trap_c(scause,
   stval, sepc) returning the resume PC; sret.
5. A tiny test runner convention: each test prints PASS/FAIL line and exits with a code your lockstep harness reads.
6. Makefile rules to build sw/mmu/tests/*.c into .elf/.bin/.dis with the known-good flags.
7. One smoke test per piece: boot to S, enable paging with identity map, trigger a deliberate store page fault to an
   unmapped address handled by a stub that maps and retries.
RULES: run the smoke tests on Spike first (they must pass there), then on the RTL sim.
ACCEPTANCE: smoke tests pass on Spike and on RTL; disassembly of the handler reviewed (state what you checked).
````

---

### B10b — Directed test suite (≥40)

````text
BLOCK B10b — Directed test suite in sw/mmu/tests/.
ATTACH: B10a zip, HANDOFF.md, roadmap (§6 test list), full guide.

TASK
Write at least 40 directed tests, each self-checking, grouped: translation (identity, remap_4k, superpage_4m,
super_misaligned_fault), permissions ({r,w,x} x {u,s}, sum_on_off, mxr_on_off), A/D (load/store/fetch fault,
D4 recovery), structure faults (invalid_l1, invalid_l0, reserved_wnr, nonleaf_l0), ASID/global, sfence (4 forms,
stale-without-sfence), MPRV, fault recovery (ifetch, store, nested fault in handler), satp write then fetch,
ptw_during_muldiv_stall, fault_in_branch_shadow, misc.
Each test: setup tables -> provoke -> read scause/stval/sepc into registers (so they appear in commit logs) ->
check -> print PASS/FAIL.
Run ALL tests first on Spike, then in lockstep on the RTL sim (FUSION_EN=0, configs as in HANDOFF).
For every RTL failure: classify (RTL bug / test bug / Spike config) with evidence; fix tests that are wrong;
list RTL bugs with file:line and minimal reproducer; do NOT patch RTL in this block unless the fix is one line
and you show the lockstep diff proving it.
ACCEPTANCE: >=40 tests built; table of Spike result vs RTL result; list of open RTL bugs.
````

---

### B10c — Demand-paging demo

````text
BLOCK B10c — demo_demand_paging.c and a 75-second demo plan.
ATTACH: B10b zip, HANDOFF.md.

TASK
1. demo_demand_paging.c: S-mode touches unmapped VA region 0x40000000..0x40010000; handler allocates a physical
   page from the pool, map_4k, sfence.vma for that VA, sret, retry succeeds; prints per-fault line (cause, stval,
   mapped PA) and a final summary (faults handled, pages mapped, TLB hit/miss counters if exposed).
2. Add a mini workload: write a pattern across 16 pages, read back, verify; then a user-mode (U) section that
   tries to touch an S-only page and gets killed gracefully (handler reports and continues).
3. Run on Spike and on RTL sim; save UART logs under docs/results/.
4. Write docs/demo_script.md: 75-second storyboard (what is on screen, what is said, exact commands to record).
ACCEPTANCE: demo log identical on Spike and RTL (except counters); script written.
````

---

### B11a — Lockstep harness for MMU

````text
BLOCK B11a — Lockstep harness extension for paging tests.
ATTACH: latest zip, existing harness/run_lockstep_pipeline.sh and comparison scripts, HANDOFF.md.

TASK
1. tb/lockstep/run_lockstep_mmu.sh: builds every sw/mmu/tests/*.c, runs Spike (--priv=msu, same memory map)
   and the RTL sim for each config in HANDOFF, compares commit logs (PC, rd writes, CSR writes, trap entries) and
   reports PASS/FAIL per test with the first divergence line.
2. Reuse the existing methodology: wipe obj_dir*/sim_* before runs; md5sum-diff the sim binary actually executed;
   redirect the per-cycle trace to /dev/null; summary with counts per config.
3. First-divergence reporter: print PC, instruction (from .dis), Spike vs RTL values, last 5 commits.
4. Add `make lockstep` target and a machine-readable JSON summary.
ACCEPTANCE: run on the B10b tests, show the real summary table.
````

---

### B11b — Random program + page-table lockstep, closure

````text
BLOCK B11b — Random programs with random page tables, lockstep closure.
ATTACH: B11a zip, HANDOFF.md, model/pt_gen.py.

TASK
1. tb/lockstep/rand_prog.py: generates (seeded) a table set + program with random loads/stores/jumps to random
   VAs, occasional sfence.vma (all 4 forms), satp/ASID switches, SUM/MXR/MPRV toggles, with an S-mode handler that
   logs and either maps, skips, or fixes A/D. Keep programs terminating (bounded instruction count).
2. Run seeds 101..105 x >=1,000 programs, FUSION_EN=0. Log per-seed pass/fail and a repro command.
3. For each divergence: shrink to a minimal program (automatic delta-debugging is welcome), classify, report.
4. Fix only test/generator bugs here; for RTL bugs, produce a minimal repro + file:line hypothesis (a fix may be
   made if it is small and fully re-regressed; show all pass counts before and after).
ACCEPTANCE: 0 divergences or a precise list of open RTL bugs with reproducers.
````

---

### B11c — Fusion + MMU compatibility

````text
BLOCK B11c — Re-enable fusion (FUSION_EN=1) with the MMU.
ATTACH: latest zip, HANDOFF.md, audit_core.md (section on pend2), the fusion RTL.

TASK
1. Add directed tests: fused idiom5 (ADD/ADDI + zero-offset LW) where the LW takes a page fault; fused pair whose
   second instruction page-faults on fetch; fused pair across a page boundary; sfence/satp write while pend2 is
   active; walker stall while pend2_active.
2. Run the entire B10b + B11b suites on all five configs with fusion on.
3. If failures: trace with a windowed tap; identify whether the issue is precise-exception handling of pend2,
   suppression (.clear()) conditions, or flush/stall coupling. Fix with minimal edits and re-run EVERYTHING.
4. If it cannot be closed: ship a documented configuration (MMU requires FUSION_EN=0 or a specific idiom mask) and
   write the limitation in docs; do not hide it.
ACCEPTANCE: real pass tables for all configs; explicit statement of which fusion configs are MMU-compatible.
````

---

### B12 — Mutation testing

````text
BLOCK B12 — Hand-planted mutants + MCY.
ATTACH: latest zip, HANDOFF.md, full guide (T13).

TASK
1. verif/mutation/planted_mutants.py with 12 named mutants: skip A on fetch; skip D on store; ignore SUM; ignore MXR;
   remove superpage alignment check; sfence ignores ASID; ASID compare drops top bit; global bit ignored; PTW fills on
   fault; wrong store fault cause; stale satp root during walk; MPRV ignored for loads. Each applies exactly one patch
   (assert pattern matches once), runs the quick suite (formal + short lockstep + standalone), and records WHICH check
   killed it first and how long it took. Output docs/results/mutation_report.md and a CSV.
2. MCY on sv32_perm, sv32_ptw, sv32_tlb separately (formal as the oracle where possible). Cap at 200 mutants per
   block if runtime explodes; use -j appropriate for my VM.
3. Triage survivors one by one: equivalent/unreachable (justify) vs real hole (add stimulus/assert, re-run).
4. Report totals: total, killed, equivalent, kill score = killed/(total-equivalent), from the real run only.
ACCEPTANCE: 12/12 planted killed (else list gaps + fixes), MCY numbers with logs.
````

---

### B13a — Vivado: out-of-context synth + STA

````text
BLOCK B13a — Vivado batch flow and timing closure.
ATTACH: latest zip, HANDOFF.md, my Vivado project notes if any.

TASK
1. fpga/tcl/build_batch.tcl: out-of-context synth of sv32_mmu_top, then core+MMU; clock constraint file; dated run
   dirs fpga/runs/run_YYYYMMDD_vN; log, util, timing, power reports. Memory-safe settings (maxThreads 2).
2. Run it myself? You cannot; so produce scripts + a precise runbook, and when I paste back the reports, analyze.
   If I paste reports in this chat: extract WNS/WHS/LUT/FF/BRAM, the top-5 critical paths, and propose fixes in order
   (register TLB output; split lookup/permission; reduce entries).
3. Implement the proposed RTL fix behind a parameter if timing fails, and re-verify with the lockstep + formal quick
   checks.
RULES: never invent numbers; clearly mark everything NOT RUN here.
ACCEPTANCE: scripts + runbook; analysis of pasted reports; any RTL change re-verified.
````

---

### B13b — TLB sweep and plots

````text
BLOCK B13b — Sweep: TLB size vs timing/area/cycles.
ATTACH: B13a zip, reports from my Vivado runs, benchmark sources (CoreMark/Dhrystone/Embench harness).

TASK
1. Parametrize I_ENTRIES in {2,4,8} and D_ENTRIES in {2,4,8,16}; script that edits generics, runs the simulation
   workloads under paging with (a) 4 KiB mapping and (b) 4 MiB superpage mapping, and records cycles, TLB hit/miss,
   walks. Port the existing benchmark harness to run in S-mode with paging on (identity map + remaps).
2. Parse my pasted Vivado reports per design point into sweep.csv (LUT, FF, Fmax/WNS).
3. Matplotlib plots: miss rate vs entries, cycles vs entries, LUT and Fmax vs entries; write docs/results/tlb_sweep.png
   and a summary table with the best trade-off justified by data.
RULES: cycles come from simulation; Fmax/area from Vivado; never mix in one claim; state any missing design points.
ACCEPTANCE: csv + plots + written conclusions grounded in the data.
````

---

### B14 — Packaging, README, write-up, outreach

````text
BLOCK B14 — Release packaging.
ATTACH: latest zip, docs/results/*, docs/waves/*, HANDOFF.md.

TASK
1. README.md (results-first): 3-line pitch; badges; scorecard table above the fold built ONLY from files in
   docs/results/ (cite file for each number); architecture diagram as clean SVG (dark instrumentation style);
   demo GIF/video link; verification summary; mutation matrix; TLB sweep plot; 3 root-caused bug war stories taken
   from real debugging notes in HANDOFF/docs; one-command reproduce (make all); honest limitations.
2. docs/writeup.md: 5 sections (why MMUs are hard in pipelines; design decisions D1-D4; verification stack and bugs
   caught; sweep results; limitations).
3. scripts/print_scorecard.py that prints the pass/fail table from result files.
4. Resume bullets with [X] filled from logs; if a number is missing, leave [X] and list what to measure.
5. Release checklist: tag v1.0-release, version pins, license headers, CI green evidence.
RULES: if any scorecard cell has no log, write "not measured" — do not estimate.
ACCEPTANCE: README renders; every number traceable; checklist complete.
````

---

## 4. UTILITY PROMPTS

### U1 — Test failure triage

````text
A test fails. Do NOT guess. Process:
1. Re-run from a clean build and confirm the binary hash. Give me the exact commands.
2. Find the FIRST divergence vs Spike (PC, instruction, value, last 5 commits).
3. Compare CSR state (mstatus, satp, scause, stval, sepc) at that point.
4. Re-evaluate the case in model/sv32_model.py. State the 3-way result: model vs Spike vs RTL.
5. Classify: RTL bug / oracle (model) bug / test bug / Spike config / tool issue. Give evidence for the class.
6. Propose ONE hypothesis and ONE targeted per-cycle trace window (signals + cycle range). Wait for my output.
7. After the fix: re-run ALL suites on ALL configs, then add a permanent regression test.
Attached: failing test source, logs, relevant RTL.
````

### U2 — Formal counterexample triage

````text
A SymbiYosys run failed or timed out. Attached: .sby, wrapper, trace (.vcd or its text dump), RTL.
Tell me, step by step: (1) which assert failed and at which cycle; (2) the minimal input sequence; (3) is it a real
design bug, a missing assumption on INPUTS, or an unreachable state breaking induction; (4) the exact fix (RTL
change, input assume with justification, or helper invariant to add and prove first); (5) re-run commands.
If it is a timeout: propose parameter/abstraction reductions and what the claim becomes after reduction.
Never weaken an assert to make it pass without telling me exactly what guarantee is lost.
````

### U3 — Mutation survivor triage

````text
Attached: list of surviving mutants (id, location, change). For each: decide equivalent / unreachable / real hole,
with a concrete argument (or a counter-example input). For real holes write the smallest new directed test, assertion
or cover that kills it, and show the kill. Output a table: mutant, class, justification, kill artifact, new score.
````

### U4 — Spike vs RTL config mismatch

````text
Spike and the RTL disagree on behaviour that might be configuration, not a bug (A/D handling, PMP, memory map,
access fault vs page fault, misa bits, mstatus WARL fields). Read the Spike source/options for the installed
version, state exactly what Spike does in this case, compare with the spec text, and tell me: (a) is Spike spec-correct
here, (b) can the Spike config be changed to match my design, (c) otherwise how to restrict the test so the comparison is
fair, (d) what to write under Honest Limitations.
````

### U5 — Vivado timing fix

````text
Attached: timing report (top 20 paths), util report, the RTL for the paths. Give: WNS/WHS, worst path breakdown
(logic levels, fanout, routing vs logic delay), the 3 cheapest RTL changes ranked by expected gain and by verification
risk, and the area cost of each. Implement the chosen one behind a parameter, then list exactly which checks I must re-run
(formal/lockstep/sim) to trust it. Do not claim a post-change number without a new report.
````

### U6 — Hostile code review

````text
Act as a skeptical senior CPU-RTL reviewer. Review the attached files against the spec in docs/arch_spec.md:
list (1) spec violations, (2) pipeline hazards (stall/flush/forwarding/pend2), (3) reset/X issues, (4) lint/synthesis
risks (latches, widths, multi-driver), (5) missing assertions/covers, (6) things a recruiter would poke at in
an interview. Each finding: severity, file:line, evidence, suggested fix. No praise padding.
````

### U7 — ELI5 / tutor mode (use any time)

````text
Teach me <TOPIC> like I'm 5 first (one analogy, 6-8 lines), then like a college ECE student (precise definitions,
bit layouts), then give: a 5-line code example, a 3-question self-test with answers hidden until I reply, and the exact
place in my MMU project where this concept shows up. Topics list: virtual memory, TLB, page walk, superpage, ASID,
sfence.vma, precise exceptions, valid/ready handshake, 2-process FSM, SVA vs assert, k-induction, anti-vacuity covers,
mutation testing, Svade, MPRV/SUM/MXR, trap delegation, ICG/clock gating (if needed).
````

### U8 — SystemVerilog drill

````text
Quiz me on SystemVerilog needed for this project, one question at a time, escalating: always_ff vs always_comb,
blocking vs non-blocking, latch inference, packed structs/enums/packages, for-loops in RTL, parameters/generate, FSM
styles, valid/ready rules, SVA operators. After each answer: score it, correct it, then ask a harder one. Every 5
questions give me a mini coding task (<=30 lines) and review my code strictly. Track weak areas and finish with a
revision plan.
````

### U9 — Interview mock (RTL/DV/CPU)

````text
You are an interviewer at a CPU/SoC design center (Qualcomm/Arm/AMD/InCore level). Interview me on rv32_sv32_mmu:
start with a 2-minute overview, then ask 12 questions escalating from definition to design trade-off to "what if X
breaks". Wait for my answer each time; grade (0-5) with what a strong answer would add; include whiteboard tasks
(draw the page walk, write the TLB match logic, spot the bug in this snippet). End with a scorecard and a ranked list
of gaps to fix before real interviews.
````

### U10 — Debug war-story writer

````text
Here are my notes of a bug I fixed: <paste>. Write a 150-word root-cause story for the README: symptom, how it was
found (tool/evidence), root cause (file/mechanism), fix, and the permanent regression (test/assertion/mutant) added.
Plain, factual, no hype; use only facts in my notes and ask me for anything missing.
````

### U11 — Resume + LinkedIn + outreach

````text
Using ONLY the numbers in docs/results/*, rewrite my 5 resume bullets for roles: CPU/SoC microarchitecture, RTL design,
design verification. Then draft: a LinkedIn launch post (<=170 words), 3 outreach messages (startup RTL lead, MNC alumnus
referral, 10-day follow-up) with placeholders for [Name]/[Company]/[Req ID]. Flag every claim that lacks a result file.
````

### U12 — Honest-limitations audit

````text
Read the repo and README. List every claim and check it against a result file or log. Output a table: claim, evidence
file, status (supported / partially / unsupported), and the exact rewording or measurement needed. Also list limitations
I have not stated but should (scope cuts, tool constraints, simplifications like PA_W page-fault, over-flushing globals,
reduced formal depths).
````

---

## 5. Shortcuts

| Situation | Paste |
|---|---|
| New chat for next block | Preamble + the block prompt named in `NEXT_PROMPT.md` + the zip and `HANDOFF.md` |
| Block too large | Add: "Do HALF of this block only, say which half, present files before tests." |
| Something regressed | U1 with the failing test; stop adding features until green |
| Proof fails | U2 |
| Need confidence the tests are strong | B12 prompt then U3 |
| Learning a concept | U7 (or U8 for coding drills) |
| Before applying | U9, then U12 |
