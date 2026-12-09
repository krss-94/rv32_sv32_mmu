# `rv32_sv32_mmu` — Full Guide (ELI5 + All Phases + All Tutorials)

One file, four parts:

| Part | What's in it |
|---|---|
| **1. ELI5** | What an MMU is, in kid language, then the project in plain English, with one worked translation example and a glossary |
| **2. Phases 0–14** | Every phase: goal, steps, files, code skeletons, exit gate, classic bugs, time |
| **3. Tutorials** | Everything you need to write this project: SystemVerilog, FSMs, TLB/CAM, SVA, SymbiYosys, cocotb/PyUVM/pyvsc, Python golden model, RISC-V privileged, bare-metal C/asm, Spike, Verilator, Makefile/CI, Vivado Tcl, MCY, debugging playbook |
| **4. Cheat sheets** | Bit layouts, CSR numbers, trap flow, commands |

Companion file: `rv32_sv32_mmu_roadmap.md` (scope freeze, scorecard, risks). This file is the "how", that one is the "what".

> All code here is **teaching skeletons that I wrote to be correct, but not compiled in your tree**. Lint them, run them, fix them. Tool flags/APIs can drift by version, so check against your pinned versions.

---

# PART 1 — ELI5

## 1.1 The hotel analogy

Imagine a giant hotel (the computer's memory).

- Every guest (program) is told: *"You get your own private hotel. Your rooms are numbered 0, 1, 2, 3…"* Each guest believes they own the whole building. These fake room numbers are **virtual addresses**.
- In reality the guests are all squeezed into one real building with different real room numbers. These are **physical addresses**.
- Somebody must translate "guest A's room 5" → "real room 812". That translator is the **MMU** (Memory Management Unit).

Why bother?
1. **Safety:** guest A can't walk into guest B's room (isolation).
2. **Freedom:** every program thinks memory starts at 0, no matter where it really sits.
3. **Tricks:** rooms can be *"promised but not built yet"* (loaded only when needed = demand paging), or shared, or swapped to a warehouse (disk).

Linux, Android, iOS and every real OS need this. A CPU without an MMU can't run Linux.

## 1.2 The cast of characters

| Hotel thing | Real thing | One-line job |
|---|---|---|
| Room block of 4096 rooms | **Page** (4 KiB) | The unit we translate; we don't translate each byte, we translate blocks |
| Giant suite (4 MiB) | **Superpage** | One lookup covers a huge area; fewer lookups |
| The big phone book | **Page table** (stored in RAM) | Says "virtual block N lives at real block M" |
| Phone book with an index, then chapters | **Two-level table (Sv32)** | Level-1 table points to level-0 tables, so the book isn't gigantic |
| Sticky notes on your desk | **TLB** (Translation Lookaside Buffer) | Tiny, fast cache of recent translations |
| The intern who flips through the phone book | **Page-table walker (PTW)** | When there's no sticky note, walks the table in RAM (2 trips to the shelf) |
| Intern says "no such room!" and calls the manager | **Page fault** → OS handler | CPU stops the program and jumps to OS code; OS fixes it or kills the program |
| Key cards (read / write / run) | **Permission bits R, W, X** | Hardware refuses wrong kind of access |
| Staff floor vs guest floor | **U bit, privilege U/S/M** | Users can't touch OS memory |
| Each tenant has their own phone book | **ASID** | Sticky notes are labeled with the tenant name, so switching tenants doesn't wipe them |
| "Phone book changed, tear up your sticky notes!" | **`sfence.vma`** | Software tells hardware to throw away stale cached translations |
| "Someone looked at / wrote this room" flags | **A (accessed) and D (dirty) bits** | OS uses them to decide what to swap out |

## 1.3 What your project actually is

You are building the **translator desk** and bolting it onto the CPU you already built:

1. **Sticky-note boards** (two TLBs): one for instruction fetches, one for loads/stores.
2. **The intern** (hardware page-table walker): a small state machine that reads the phone book from RAM when a sticky note is missing.
3. **The rule-checker**: permission logic (R/W/X, user/supervisor, A/D bits).
4. **Upgrades to the CPU**: a new privilege level (Supervisor mode), new control registers (CSRs: `satp`, `sepc`, `scause`, `stval`…), the `sfence.vma` instruction, and *precise page faults* (the CPU must stop exactly at the bad instruction as if nothing after it happened).
5. **Proof that it's right**: compare with Spike (the reference RISC-V simulator) instruction by instruction; run formal proofs; deliberately break the design to see if tests notice (mutation).
6. **Real software**: a tiny bare-metal C "OS" that turns paging on, hits a missing page, handles the fault, maps the page and carries on.

If you can explain §1.4 below with a whiteboard marker, you understand 80% of the project.

## 1.4 One translation, with real numbers (Sv32)

32-bit virtual address is cut in three pieces:

```
 31        22 21        12 11         0
+------------+------------+------------+
|   VPN[1]   |   VPN[0]   |   offset   |
|  10 bits   |  10 bits   |  12 bits   |
+------------+------------+------------+
 "which      "which entry  "byte inside
  chapter"    in chapter"   the 4 KiB page"
```

Take **VA = `0x00403ABC`**.
- `VPN[1] = 0x00403ABC >> 22 = 1`
- `VPN[0] = (0x00403ABC >> 12) & 0x3FF = 3`
- `offset = 0xABC`

The CPU register **`satp`** holds where the top-level table lives. Say the table is at physical `0x80010000`.

1. **Level-1 read:** address = `0x80010000 + VPN[1]*4 = 0x80010004`. Suppose it contains `0x20004401`.
   - Low bit `V=1` (valid). `R=W=X=0`, so it's a **pointer**, not a final answer.
   - Its PPN = `0x20004401 >> 10 = 0x80011` → next table at physical `0x80011000`.
2. **Level-0 read:** address = `0x80011000 + VPN[0]*4 = 0x8001100C`. Suppose it contains `0x200800CF`.
   - Flags `0xCF` = `D A X W R V` set → it's a **leaf**, all permissions on.
   - PPN = `0x200800CF >> 10 = 0x80200` → page lives at physical `0x80200000`.
3. **Final physical address** = `0x80200000 + offset = 0x80200ABC`.

The walker did **2 memory reads**. The TLB remembers `VPN 0x00403 → PPN 0x80200` so next time it costs **0 extra reads**.

**Superpage:** if the level-1 entry were itself a leaf (R/W/X set), the walk stops after 1 read and that entry maps a whole 4 MiB region (its `PPN[0]` field must be zero, "aligned", else it's a fault).

**Page fault examples:** `V=0` at either level; write to a page with `W=0`; user program touching a supervisor page; leaf at level-0 missing; superpage with non-zero low PPN.

## 1.5 Why is this a good project (ELI5 for recruiters)

"I built the part of the CPU that lets many programs think they each have the whole memory to themselves. I proved with formal math and thousands of random tests that it never lets a program read where it shouldn't, and I ran a mini operating system on it."

## 1.6 ELI5 of each verification tool

| Tool | Kid-level explanation |
|---|---|
| **Spike lockstep** | Two students solve the same exam. After every question you compare answers. First mismatch = bug found, and you know exactly which question |
| **Python golden model** | A third, slow-but-simple student whose only job is to be obviously right |
| **Random tests** | A mischievous kid builds weird phone books on purpose and asks the hardware thousands of odd questions |
| **Coverage** | A checklist: "did we ever test a superpage with a user bit and a write?" Unchecked boxes = untested ideas |
| **Formal (SymbiYosys)** | Instead of trying examples, a math engine tries to *prove* "this bad thing can never happen" for ALL inputs, or hands you the exact sequence that breaks it |
| **Cover properties** | "Show me at least one example where this rule actually fires" so the proof isn't proving an empty statement |
| **Mutation testing** | Secretly insert a bug into your design, then run all tests. If none fail, your tests are asleep |
| **STA (timing)** | Checking the signal can get from A to B before the next clock tick |

## 1.7 Glossary (cheat card)

| Term | Meaning |
|---|---|
| VA / PA | Virtual / Physical address |
| VPN / PPN | Virtual / Physical Page Number (address without the 12-bit offset) |
| PTE | Page Table Entry (32-bit in Sv32) |
| Leaf / pointer PTE | Final mapping / link to next table |
| TLB hit / miss | Translation cached / not cached |
| PTW | Page-table walker (hardware FSM) |
| ASID | Address-space ID (9 bits in Sv32) |
| `satp` | CSR: translation mode + ASID + root table page number |
| `sfence.vma` | Instruction that flushes TLB entries |
| Svade | Variant: A/D bits are **not** updated by hardware, hardware faults and software fixes (what you implement) |
| SUM / MXR / MPRV | `mstatus` bits: S may access U pages / loads may read exec-only pages / M-mode loads use translation as if lower privilege |
| Precise exception | Everything before the faulting instruction is done; it and everything after has no effect |
| CAM | Content-addressable memory (compare input against all entries in parallel, which is what a TLB is) |
| CSR | Control and status register |
| ADR | Architecture decision record (short doc explaining a design choice) |


---

# PART 2 — PHASES 0–14

**Timeline map** (matches the 7-week roadmap):

| Phase | Name | Week |
|---|---|---|
| 0 | Setup + core audit + go/no-go | Day 0–2 |
| 1 | Spec freeze + Python golden model | Day 2 – W1 |
| 2 | `sv32_pkg` + `sv32_perm` | W1 |
| 3 | `sv32_tlb` | W1 |
| 4 | `sv32_ptw` | W1 |
| 5 | `sv32_ptw_arb` + `sv32_mmu_top` | W1–W2 |
| 6 | Standalone verification (cocotb → PyUVM + coverage) | W2 |
| 7 | Formal proofs + CI (**MVP tag**) | W2 |
| 8 | Core retrofit: S-mode, CSRs, traps (paging still off) | W3 |
| 9 | Pipeline integration: ITLB/DTLB/PTW, precise faults | W4 |
| 10 | Bare-metal software + directed tests | W4 |
| 11 | Lockstep closure with paging ON + random programs | W4–W5 |
| 12 | Mutation testing | W5 |
| 13 | FPGA synth + STA + TLB sweep | W6 |
| 14 | Packaging, demo, write-up, outreach | W7 |

**Phase template used below:** Goal → ELI5 → Prereqs → Steps → Files → Exit gate → Classic bugs.

---

## Phase 0 — Setup, core audit, go/no-go (Day 0–2)

**Goal:** know exactly what your core can and can't do before writing a line of MMU RTL.

**ELI5:** Before building a new room onto your house, check where the pipes and wires run.

**Steps**
1. `git init rv32_sv32_mmu`; create the tree in the roadmap §11; Apache-2.0 license; branch `feat/w0-audit`.
2. Pin tools in `env/versions.env`: Verilator, OSS CAD Suite (Yosys, SymbiYosys, MCY), Python venv (`cocotb`, `pyuvm`, `pyvsc`), Spike commit hash, Vivado version. Write `--version` outputs into that file.
3. **Core audit.** Open your RTL and answer, in `docs/audit_core.md`, each question with file+line references:
   - Does `csr_file.sv` track privilege level? Which `mstatus` bits exist? Is there `mret`? `medeleg`?
   - How are exceptions taken today (illegal instr, ecall)? Where is the flush signal? What does `flush_ex`/`stall_*` do on a trap?
   - IF stage: is imem read combinational from `pc` or registered?
   - MEM stage: where is the effective address computed (EX) and used (MEM)? Is dmem read combinational or registered (1-cycle latency)?
   - Is there a free dmem port cycle for a walker, or must the walker stall MEM?
   - Which instructions are fused (idiom1–5) and where is `pend2` committed? (Interaction risk, see Phase 9.)
4. **Decide and record ADRs** in `docs/decisions/`:
   - **D1** DTLB lookup placement (MEM stage, recommended).
   - **D2** ITLB placement (IF stage, miss stalls IF only).
   - **D3** `FUSION_EN=0` until Phase 11.
   - **D4** A/D rule: *an A/D-caused failure on a TLB hit drops that entry and re-walks* (so a stale `A=0/D=0` entry can never cause an endless fault after software fixes the PTE; this also matches Spike's behaviour).
5. **Spike gate:** write 3 tiny Sv32 bare-metal probes (identity map; one remap; one fault). Run them in Spike (see Tutorial T11). Confirm you can read `scause`/`stval`.
6. **Tool smoke test:** Verilator lint of a 20-line module; one cocotb test; one `sby` run in `prove` mode; `mcy --help`; one Vivado batch synth of a trivial module.

**Files:** `docs/audit_core.md`, `docs/decisions/D1..D4.md`, `env/versions.env`, `sw/probe/*.S`.

**Exit gate:** audit written, D1–D4 recorded, Spike runs probes, all 4 tools exit 0. Tag `v0.0-audit`.

**Classic bugs / traps:** Spike ISA string mismatch (needs S+U); building with stale binaries (always wipe `obj_dir_*` and `md5sum` the final sim binary before trusting a run).

---

## Phase 1 — Spec freeze + Python golden model (Day 2 – Week 1)

**Goal:** a written spec and an executable "obviously correct" model.

**ELI5:** Write the rulebook first, then hire a slow, careful referee before building any players.

**Steps**
1. Write `docs/arch_spec.md` v1.0: scope (roadmap §2), VA/PTE/satp layouts (Part 4), fault list, interface timing diagrams of `sv32_mmu_top` (ASCII is fine), sfence semantics, parameters.
2. Implement `model/sv32_model.py` (full code in Tutorial T8): `walk()`, `check_perm()`, `translate()`.
3. Implement `model/pt_gen.py`: builds random page tables into a Python dict "memory" (random mix of 4K, 4M, invalid, non-leaf-at-L0, misaligned super, W-without-R, random A/D/U/G).
4. **Cross-check the model against Spike**: for the same table, run a bare-metal program that touches N random VAs and prints result/fault; compare with `translate()`. Fix the model until all agree. **Do not trust the oracle until Spike agrees with it.**

**Files:** `docs/arch_spec.md`, `model/sv32_model.py`, `model/pt_gen.py`, `tb/lockstep/model_vs_spike.py`.

**Exit gate:** 1,000 random (table, VA, access, priv, sum, mxr) cases: model == Spike.

**Classic bugs:** forgetting that S-mode can never fetch from a U page even with SUM; superpage PA formula (`ppn1<<22 | vpn0<<12 | offset`); `MPRV` only affects loads/stores.

---

## Phase 2 — `sv32_pkg.sv` + `sv32_perm.sv` (Week 1)

**Goal:** types and the permission function, the smallest block, proven exhaustively.

**ELI5:** The security guard's rulebook as a truth table.

**Steps**
1. Write the package (Tutorial T1.5 has the code): `pte_t`, `satp_t`, `acc_e`, `prv_e`, cause constants.
2. Write `perm_ok()` as a function, then wrap in `sv32_perm.sv` with registered/combinational output (start combinational).
3. Standalone test: iterate **all** combinations (PTE flag bits 8 × acc 3 × priv 3 × sum 2 × mxr 2 = 1,152) against the Python model.
4. Formal exhaustive proof: compare against an *independently written* reference (a truth table emitted from Python).

**Exit gate:** 1,152/1,152 match; lint clean.

**Classic bugs:** `X`-only page with `MXR` for loads; store requires W *and* D (Svade); U-page + S-mode + fetch is always illegal.

---

## Phase 3 — `sv32_tlb.sv` (Week 1)

**Goal:** fully-associative, parameterized TLB with flush forms.

**ELI5:** A small board of sticky notes. Ask "do you have a note for this room?" and all notes check themselves at the same time.

**Design points**
- Entry = `{valid, super, global, asid, vpn[19:0], ppn[21:0], u,x,w,r,a,d}`.
- Lookup is combinational: match = `valid && (global || asid==cur_asid) && (super ? vpn[19:10]==tag[19:10] : vpn==tag)`.
- Output PPN for a superpage = `{ppn[21:10], va_vpn[9:0]}` (low 10 bits come from the VA).
- Replacement: round-robin pointer (add pseudo-LRU later only if time).
- Fill: if the tag already exists, overwrite that entry, else write the victim; never create duplicates.
- Flush forms: `sfence.vma` with rs1=x0/≠x0, rs2=x0/≠x0 (4 forms). Over-flushing is legal; under-flushing is a bug. Verify global-page behaviour against the spec text.
- **Kill rule:** if `sfence.vma` retires while a walk is in flight, the walk is aborted (`kill`) and must not fill.

**Code:** Tutorial T3 (complete module).

**Exit gate:** directed sim (fill, hit, miss, superpage hit, ASID mismatch, global, 4 flush forms, replacement wrap); lint clean.

**Classic bugs:** superpage tag compare uses full VPN; flush forgets superpage entries; fill and sfence same cycle (add `assume` that the core never does both, and drop stale fills in the core).

---

## Phase 4 — `sv32_ptw.sv` (Week 1)

**Goal:** 2-level walker FSM with all structural faults.

**ELI5:** The intern's checklist: read chapter index → is it a final answer or a pointer? → read chapter → is it valid?

**FSM:** `IDLE → REQ1 → WAIT1 → (leaf? RESP : REQ0) → WAIT0 → RESP → IDLE`, plus `kill` from any state.

**Faults it detects (structural):** `V=0`; `R=0 && W=1`; level-1 leaf with `PPN[0]≠0`; non-leaf at level 0. Permission and A/D checks are done *outside* using the TLB entry (so they use the current privilege/SUM/MXR).

**Code:** Tutorial T3.4 (complete module).

**Exit gate:** against a Python memory model: random tables → result equals `walk()`; max 2 memory reads per walk; `kill` mid-walk returns to IDLE with no response.

**Classic bugs:** latching VA/`satp` a cycle late; double response after `kill`; assuming response in the same cycle as grant.

---

## Phase 5 — `sv32_ptw_arb` + `sv32_mmu_top` (Week 1–2)

**Goal:** glue: two TLBs, one walker, one arbiter, one clean core-facing interface.

**ELI5:** Two desks (instruction desk, data desk), one intern. A receptionist decides who the intern helps next.

**Interface idea (core side)**
```
// per port (I and D)
input  req_valid, req_va, req_acc
output resp_valid(hit or fault), resp_pa, resp_fault, resp_cause, resp_stall(miss, walking)
// shared
input  satp, priv, sum, mxr, mprv_eff_priv_for_D
input  sfence_valid, sfence_va_all, sfence_asid_all, sfence_vpn, sfence_asid
output mem_req_* / input mem_rsp_*      // walker's memory port, arbitrated by the core
```

**Behaviour**
1. Lookup in TLB → `hit && perm_ok` → return PA this cycle.
2. `hit && !perm_ok`: if failure is **only** A/D → invalidate entry and treat as miss (D4); else → fault.
3. Miss → request to arbiter → walker → on `resp`: if structural fault → fault; else fill TLB, re-run permission check, then return PA or fault.
4. Bare mode (`satp.MODE=0`) or M-mode (without MPRV for data) → bypass: `PA = VA`.
5. Arbitration: D-priority by default (parameter `ARB_MODE`), one walk at a time, **bounded wait** property.

**Files:** `rtl/mmu/sv32_ptw_arb.sv`, `rtl/mmu/sv32_mmu_top.sv`.

**Exit gate:** top-level directed sim with a simple memory model; I and D contending; sfence mid-walk.

**Classic bugs:** I-side starvation by D-side; filling the wrong TLB (remember who requested); returning a stale response to a requester who has moved on (tag each walk with requester ID + a `kill` generation bit).

---

## Phase 6 — Standalone verification (Week 2)

**Goal:** random testing of `sv32_mmu_top` against the Python model, with coverage.

**ELI5:** The mischievous kid builds weird phone books and the referee checks every answer.

**Steps**
1. **cocotb first** (Tutorial T7.1): clock, reset, memory-model coroutine serving walker reads from the Python dict, drive random requests, compare to `translate()`.
2. **PyUVM wrapper** (Tutorial T7.2): agents for `cpu_req` (I and D), `mem_slave` (with random latency), `ctrl` (satp/priv/sum/mxr/sfence); scoreboard calls the Python model.
3. **Sequences:** random-table sweep; "hammer one page" (hit paths); "sfence storm"; "ASID thrash"; "I/D contention".
4. **Coverage** (Tutorial T7.3, `pyvsc`): the crosses in the roadmap §5.2. Run ≥5 seeds × ≥10,000 translations.
5. Verilator coverage: `--coverage-line --coverage-toggle` (+ `--coverage-fsm` if your pinned Verilator supports it); add `verilator_coverage` merge into `make cov`.

**Exit gate:** 5 seeds, 0 mismatches, functional coverage 100% (or each hole explained as unreachable).

---

## Phase 7 — Formal proofs + CI (Week 2, **MVP tag**)

**Goal:** a "resume-ready" artifact even if the rest slips.

**ELI5:** Ask a math engine to try *every possible* input sequence to break your rule.

**Steps**
1. Write formal wrappers per block (Tutorial T6): `perm_formal.sv`, `tlb_formal.sv`, `ptw_formal.sv`, `arb_formal.sv`.
2. Properties (roadmap §5.3 list). Write checks in **immediate-assertion style** inside clocked blocks (portable in Yosys' free frontend); keep real `assert property` for Verilator simulation (Tutorial T5.5).
3. Use small parameters in formal (TLB 2–4 entries, abstract memory) and prove with `mode prove` (k-induction). Fall back to bounded `mode bmc` with explicit depth if induction doesn't close, and **say so** in the results.
4. Pair every assert with `cover`s (Tutorial T6.5).
5. GitHub Actions: lint, formal (`sby -f`), 1 short sim. Badge in README.

**Exit gate:** `make formal` green, covers all reachable, CI green. Tag `v0.2-mvp-formal`.

**Classic bugs:** vacuous proofs from over-constrained `assume`; induction failing because of unreachable-but-not-excluded states (add helper invariants); yosys parser choking on packages/structs (Tutorial T6.6).

---

## Phase 8 — Core retrofit: S-mode, CSRs, traps (Week 3)

**Goal:** a core that supports M/S/U, delegation and `sret`, *with paging still off*, still 100% green on your existing 92-test lockstep suite.

**ELI5:** Before adding the translator desk, give the building a staff floor and a manager call-button.

**Steps**
1. **Privilege state:** 2-bit `priv` register, reset to M.
2. **CSRs to add/extend** (numbers in Part 4): `sstatus` (masked view of `mstatus`), `stvec`, `sscratch`, `sepc`, `scause`, `stval`, `satp`, `medeleg`; `mstatus` fields SIE/SPIE/SPP/MPRV/SUM/MXR; `mideleg` optional (read-as-zero is allowed if no interrupts).
3. **Trap unit:** at the commit point of a trapping instruction: choose S vs M target (`medeleg[cause] && priv<=S`), write `xepc/xcause/xtval`, update `xPP/xPIE/xIE`, set `priv`, redirect PC to `xtvec`, flush younger instructions (reuse your precise-flush path).
4. **Return instructions:** `sret` (also `mret` updates: set priv from MPP, clear MPRV if new priv ≠ M).
5. **Illegal-access checks:** U-mode access to S/M CSRs → illegal instruction; `sfence.vma` in U-mode → illegal; S-mode `sfence.vma` with `mstatus.TVM`... (TVM optional, document if skipped).
6. **`sfence.vma` decode** (no-op for now, but decoded with rs1/rs2 fields).
7. **Tests:** `t_priv_ecall_{u,s,m}`, `t_medeleg_ecall_s`, `t_sret_basic`, `t_mret_mpp`, `t_csr_s_view`, `t_illegal_csr_from_u`. Run in lockstep vs Spike (`--priv=msu`).

**Exit gate:** old 92/92 still pass + new priv tests pass vs Spike. Tag `v0.3-smode`.

**Classic bugs:** `sstatus` writes leaking into M-only bits; `mret` forgetting `MPP←U`; trap from U-mode going to M when delegated to S; `sepc` low bit handling; CSR instructions with `rs1=x0` must not write.

---

## Phase 9 — Pipeline integration (Week 4, **headline**)

**Goal:** page translation active in the pipeline with precise page faults.

**ELI5:** Put the translator desk between the CPU and the hotel, and make sure when it says "no such room" the CPU stops at exactly the right instruction.

**Steps**
1. **Fetch side (D2):** `pc → ITLB`. Hit → PA to imem. Miss → freeze IF (`stall_pc_ifid`), start walk, retry on fill. Fault → tag the fetched instruction `fault_valid` with cause 12, `tval = pc`. The trap is **taken when that instruction reaches commit** (an earlier branch may still redirect past it).
2. **Data side (D1):** in MEM, `eff_addr → DTLB` (privilege = `MPRV ? MPP : priv`). Hit → PA to dmem. Miss → stall MEM until walk done. Fault → trap cause 13/15, `tval = VA`, **no memory write/read side effect**.
3. **Walker memory port:** arbitrate with MEM-stage accesses. Walker never injects when MEM is committing a store; MEM and walker never both drive dmem.
4. **`satp` write:** serialize (flush IF/ID/EX after the write commits).
5. **`sfence.vma`:** perform at commit: flush TLB forms, `kill` in-flight walk, flush younger instructions (their translations may be stale).
6. **Stall interplay:** run tests with `muldiv_active` stall overlapping a miss; remember that forwarding must stay live during stalls (your `wb_reg_write_fwd` lesson).
7. **Debug hooks:** FUSE-style tap: per-cycle print of `{state, stall, flush, tlb_hit, walk_state}` in a window around a chosen PC.

**Exit gate:** Phase 10 tests (basic ones) pass in lockstep with paging on, fetch and data side. Waveform: miss → walk → fill → retry. Tag `v0.4-paging-lockstep`.

**Cut-line:** fetch side first; if DTLB slips, ship I-side translation + D identity and document.

**Classic bugs:** page fault on a **squashed** speculative fetch must not trap (the tag rides with the instruction; flush kills it); store executes before fault is noticed; `stval` captures wrong VA; walker response consumed by wrong stage after a flush (generation bit).

---

## Phase 10 — Bare-metal software + directed tests (Week 4)

**Goal:** C/asm tests that exercise every rule, plus the demand-paging demo.

**ELI5:** Write a tiny "operating system" that sets up the phone book and fixes missing rooms.

**Steps**
1. `crt0_mmu.S`: M-mode boot → set `mtvec`, `medeleg`, `MPP=S`, `mepc=s_main`, `mret` (Tutorial T10).
2. `pt_build.c`: static L1 + pool of L0 tables, `map4k`, `map4m`, identity-map code/stack/UART.
3. `trap_s.S` + `trap_s.c`: S-mode handler: read `scause`, `stval`, `sepc`; fix or fail; `sret`.
4. Tests (names in roadmap §6). Each prints `PASS`/`FAIL` via UART and returns a result code your harness checks.
5. `demo_demand_paging.c`: touch unmapped VA → fault → handler allocates a physical page, maps it, `sfence.vma`, `sret` → retry succeeds → prints values.

**Gotchas for your platform:** UART writes alias to `mem[0..3]` quirk (harmless unless a test returns to reset vector); link with `-march=rv32im_zicsr -mabi=ilp32`; no libc, so reuse your `miniprintf.c` harness; `.bss` word-aligned.

**Exit gate:** ≥40 directed tests built; ≥30 passing at this point.

---

## Phase 11 — Lockstep closure with paging ON (Week 4–5)

**Goal:** zero divergences across directed + random programs, then re-enable fusion.

**Steps**
1. Extend `run_lockstep_pipeline.sh` to run `sw/test/mmu/` with Spike `--priv=msu` and compare commit logs (PC, rd write, CSR writes, trap cause/tval).
2. **Random generator:** `tb/lockstep/rand_prog.py` builds a random page table + random sequence of loads/stores/fetch-jumps to random VAs + occasional `sfence.vma`, `satp` switch, SUM/MXR toggles, with a handler that logs and skips/maps.
3. Run ≥5 seeds × ≥1,000 programs. Log each seed's pass/fail, repro command, and the first divergence.
4. Triage every divergence: RTL bug, model assumption, or Spike config. Write the ones worth telling as war stories in `docs/waves/` + README.
5. **Fusion re-enable:** run the same suites with `FUSION_EN=1`; add `t_fused_load_pagefault` and `t_fused_pair_across_page`. If it breaks and you can't fix it, ship MMU configs with fusion off and document that honestly.
6. After every RTL change: wipe `obj_dir_*`, rebuild, `md5sum`-diff the final sim binary vs what the harness runs.

**Exit gate:** 100% match; coverage targets met. Tag `v0.5-verif-closure` (after Phase 12 numbers land).

---

## Phase 12 — Mutation testing (Week 5)

**Goal:** prove the test suite can actually catch bugs.

**ELI5:** Break the design on purpose; a good suite screams.

**Steps**
1. **Hand-planted (12):** list in roadmap §5.4. `planted_mutants.py` applies each as a `sed`/patch to a copy of the RTL, runs the quick suite (formal + short lockstep + standalone), records **which check killed it** and how many cycles/tests it took.
2. **MCY:** target `sv32_perm`, `sv32_ptw`, `sv32_tlb` separately (smaller = faster). Cap at 200 sampled mutants if runtime explodes. Triage survivors: equivalent/unreachable (document) vs real hole (add stimulus/assert, re-run).
3. Fill `docs/results/mutation_report.md`.

**Exit gate:** 12/12 planted killed; MCY ≥90% of non-equivalent mutants killed (or the honest number and why).

**Classic bugs:** a planted mutant "survives" because the quick suite doesn't include the test that would catch it, so add that test, don't just argue it away.

---

## Phase 13 — FPGA synth, STA and TLB sweep (Week 6)

**Goal:** measured timing/area and the microarchitecture sweep.

**Steps**
1. Out-of-context synth of `sv32_mmu_top` first (avoids the memory crash you saw), then core + MMU (Tutorial T12.3).
2. Constraints: single clock; if you target a real board, add pin/XDC; else OOC with a period.
3. Close timing. If failing: register TLB output; split lookup/permission over 2 cycles; reduce entries.
4. **Sweep:** DTLB ∈ {2,4,8,16} × ITLB ∈ {2,4,8}: measure LUT/FF/Fmax (Vivado) and cycles + TLB miss rate (simulation) on CoreMark/Embench under paging, with (a) 4 KiB mapping and (b) 4 MiB superpage mapping. Plot with Matplotlib.
5. Commit raw reports to `docs/reports/`; every table cell traces to a file.
6. If you have a board: bitstream + UART run of the demand-paging demo; ILA capture of a walk.

**Exit gate:** reports + `tlb_sweep.png` + `fpga_sta.md`. Tag `v0.6-fpga-sweep`.

---

## Phase 14 — Packaging, demo, write-up, outreach (Week 7)

1. README (results-first): scorecard above the fold, architecture diagram (SVG; you like those), demo GIF, 3 bug war stories, repro command, honest limitations.
2. 75-second demo: left = waveform/UART, right = code. Script: *translate → miss → walk → fill → fault → handler → retry → sweep plot → CI green.*
3. Write-up: (1) why MMUs are hard in pipelines, (2) design decisions D1–D4, (3) verification stack and the bugs it caught, (4) sweep results, (5) limitations.
4. Resume bullets: roadmap §13, fill `[X]` only from logs.
5. Outreach: 15–20 personalised messages/week to RISC-V/CPU/SoC folks (InCore, Mindgrove, Signalchip, Qualcomm/Arm/AMD CPU teams, alumni). Tag `v1.0-release`.


---

# PART 3 — TUTORIALS

Order to read: **T1 → T2 → T3** (write RTL), **T4** (simulate), **T5 → T6** (prove), **T7 → T8** (random + oracle), **T9 → T10 → T11** (CPU/software/Spike), **T12 → T13** (tooling, mutation), **T14** (debugging).

---

## T1 — SystemVerilog for this project

### T1.1 Verilog vs SystemVerilog quick map

| Old Verilog | Use this (SystemVerilog) | Why |
|---|---|---|
| `reg` / `wire` | `logic` | One type for both; compiler infers driver kind |
| `always @(posedge clk)` | `always_ff @(posedge clk)` | Tool warns if you write combinational behaviour |
| `always @(*)` | `always_comb` | Auto sensitivity list; warns on latches |
| `` `define `` constants | `localparam` / `parameter` | Scoped, typed |
| magic numbers | `enum` | Readable FSM states, waveform names |
| bit slicing by hand | `struct packed` | Name fields (PTE flags) |
| global `include` mess | `package` + `import` | Shared types |

### T1.2 Combinational vs sequential, blocking vs non-blocking

```systemverilog
// Sequential: flip-flops. Use non-blocking (<=).
always_ff @(posedge clk) begin
  if (!rst_n) q <= '0;
  else        q <= d;
end

// Combinational: wires/gates. Use blocking (=). Give EVERY output a default.
always_comb begin
  y = 1'b0;                 // default avoids latches
  if (sel) y = a;
end
```
**Rules that prevent 90% of bugs**
1. `always_ff` → only `<=`. `always_comb` → only `=`.
2. Assign every output in every branch of `always_comb` (defaults at the top).
3. One driver per signal (don't assign the same signal from two `always` blocks).
4. Don't read a signal in the same block that assigns it *later* with `<=` and expect the new value (non-blocking updates at the end of the time step).
5. Use **synchronous reset** consistently in this project (`if (!rst_n)` inside the clocked block).

### T1.3 Parameters, `localparam`, `generate`, `for`

```systemverilog
module foo #(parameter int ENTRIES = 4, parameter bit USE_PLRU = 0) (...);
  localparam int IDXW = $clog2(ENTRIES);      // ENTRIES must be >= 2
  // for loop inside always_comb = unrolled hardware, not a runtime loop
  always_comb begin
    for (int i = 0; i < ENTRIES; i++) ...
  end
  // generate: create module instances or blocks conditionally
  generate if (USE_PLRU) begin : g_plru ... end else begin : g_rr ... end endgenerate
endmodule
```
Mental model: a `for` loop in RTL **stamps out copies of hardware**; bounds must be constants.

### T1.4 Enums, structs, packages

```systemverilog
typedef enum logic [1:0] {IDLE, WORK, DONE} state_e;   // waveform shows names
state_e st, st_n;

typedef struct packed {                 // packed = one contiguous bit vector
  logic [11:0] ppn1;
  logic [9:0]  ppn0;
  logic [1:0]  rsw;
  logic d, a, g, u, x, w, r, v;
} pte_t;                                 // 12+10+2+8 = 32 bits, MSB first

pte_t p;
assign p = pte_t'(raw32);               // cast 32-bit word to struct
// p.v, p.ppn1 ... ; {p.ppn1,p.ppn0} is the 22-bit PPN
```

### T1.5 `sv32_pkg.sv` (complete)

```systemverilog
package sv32_pkg;

  typedef enum logic [1:0] {ACC_FETCH = 2'd0, ACC_LOAD = 2'd1, ACC_STORE = 2'd2} acc_e;
  typedef enum logic [1:0] {PRV_U = 2'b00, PRV_S = 2'b01, PRV_M = 2'b11}         prv_e;

  localparam logic [3:0] CAUSE_INST_PF  = 4'd12;
  localparam logic [3:0] CAUSE_LOAD_PF  = 4'd13;
  localparam logic [3:0] CAUSE_STORE_PF = 4'd15;

  typedef struct packed {
    logic [11:0] ppn1;
    logic [9:0]  ppn0;
    logic [1:0]  rsw;
    logic d, a, g, u, x, w, r, v;
  } pte_t;

  typedef struct packed {
    logic        mode;      // 1 = Sv32, 0 = Bare
    logic [8:0]  asid;
    logic [21:0] ppn;       // root table page number
  } satp_t;

  function automatic logic [3:0] fault_cause(acc_e acc);
    case (acc)
      ACC_FETCH: return CAUSE_INST_PF;
      ACC_LOAD : return CAUSE_LOAD_PF;
      default  : return CAUSE_STORE_PF;
    endcase
  endfunction

  // Permission check on a leaf PTE for one access.
  // prv = EFFECTIVE privilege (data accesses use MPP when MPRV=1).
  function automatic logic perm_ok(pte_t p, acc_e acc, prv_e prv, logic sum, logic mxr);
    logic ok;
    if (prv == PRV_U)  ok = p.u;                       // user needs a U page
    else if (p.u)      ok = sum && (acc != ACC_FETCH); // S on U page: SUM, never fetch
    else               ok = 1'b1;
    case (acc)
      ACC_FETCH: ok = ok & p.x;
      ACC_LOAD : ok = ok & (p.r | (mxr & p.x));
      ACC_STORE: ok = ok & p.w;
      default  : ok = 1'b0;
    endcase
    ok = ok & p.a;                                     // Svade: A must be set
    if (acc == ACC_STORE) ok = ok & p.d;               // stores need D set
    return ok;
  endfunction

  // True if the ONLY thing wrong is A/D (so the MMU should re-walk, rule D4).
  function automatic logic only_ad_fail(pte_t p, acc_e acc, prv_e prv, logic sum, logic mxr);
    pte_t q;
    q = p; q.a = 1'b1; q.d = 1'b1;
    return !perm_ok(p, acc, prv, sum, mxr) && perm_ok(q, acc, prv, sum, mxr);
  endfunction

endpackage
```
Use it as `import sv32_pkg::*;` inside modules (before the port list for ports that use its types).

### T1.6 Functions and tasks
- `function automatic` = pure combinational helper. No delays. Great for permission checks and address math.
- `task` = can have timing (testbench only).

### T1.7 `case`, `unique case`, X-propagation
```systemverilog
unique case (st)       // simulator warns if two arms match or none match
  S_IDLE: ...
  default: ...         // keep a default anyway
endcase
```
Avoid `casex`/`casez` in RTL except for deliberate priority/don't-care.

### T1.8 Common synthesis/lint gotchas (Verilator `-Wall` will show these)
| Warning | Meaning | Fix |
|---|---|---|
| `LATCH` | A branch of `always_comb` didn't assign an output | Add default at top |
| `WIDTH` | Operand widths differ | Explicit size/cast; `'0` instead of `0` |
| `UNUSED` | Signal never read | Remove or `/* verilator lint_off UNUSED */` with a reason |
| `MULTIDRIVEN` | Two blocks drive one signal | Merge |
| `COMBDLY` | `<=` in `always_comb` | Use `=` |
| `BLKSEQ` | `=` in `always_ff` | Use `<=` |

### T1.9 Exercises (do these before Phase 2)
1. Write a 4-bit counter with enable and sync reset; simulate with Verilator.
2. Write a priority encoder over 8 requests with a `for` loop in `always_comb`.
3. Write a 3-state FSM with `enum`, 2-process style, and a `cover` that each state is visited.
4. Write the 1,152-case exhaustive testbench for `perm_ok`.

---

## T2 — FSM writing template (use for the PTW, trap unit, arbiter)

**Two-process style** (clean, waveform-friendly, formal-friendly):

```systemverilog
typedef enum logic [2:0] {S_IDLE, S_A, S_B, S_DONE} state_e;
state_e st, st_n;

// Process 1: next-state + outputs (pure combinational)
always_comb begin
  st_n   = st;           // default: stay
  out_v  = 1'b0;         // defaults for every output
  unique case (st)
    S_IDLE: if (go)              st_n = S_A;
    S_A   : begin out_v = 1'b1;  if (ready) st_n = S_B; end
    S_B   :                      st_n = S_DONE;
    S_DONE:                      st_n = S_IDLE;
    default:                     st_n = S_IDLE;
  endcase
end

// Process 2: state + data registers (sequential)
always_ff @(posedge clk) begin
  if (!rst_n) st <= S_IDLE;
  else        st <= st_n;
end
```
**FSM checklist**
- Does every state have an exit? (Draw the graph; no dead-ends except by design.)
- What happens on `kill`/flush in *every* state?
- Are outputs registered or combinational? (Handshake outputs that cross units are safer registered.)
- Do you hold `valid` until `ready`, and keep the payload stable while `valid && !ready`? (AXI-style stability; assert it formally.)
- Write the **legal-transition SVA/assert** and a **cover per state**.

**Valid/ready handshake**: transfer happens on the cycle where `valid && ready`. Never make `valid` depend combinationally on `ready` (deadlock risk).

---

## T3 — Writing the MMU blocks (TLB, walker)

### T3.1 CAM idea
A TLB is a CAM: every entry compares its tag to the lookup key **in parallel** (a `for` loop stamps out N comparators), then you OR the results and mux out the matching entry. Cost grows linearly with entries; delay grows with the compare + priority mux, which is why large TLBs get registered outputs.

### T3.2 `sv32_tlb.sv` (complete)

```systemverilog
module sv32_tlb
  import sv32_pkg::*;
#(
  parameter int ENTRIES = 4                       // must be >= 2
) (
  input  logic        clk,
  input  logic        rst_n,

  // ---- lookup (combinational) ----
  input  logic [19:0] lk_vpn,                     // va[31:12]
  input  logic [8:0]  cur_asid,
  output logic        lk_hit,
  output pte_t        lk_pte,                     // flags + (resolved) PPN, ready for perm_ok
  output logic [21:0] lk_ppn,                     // resolved PPN (superpage uses va bits)
  output logic        lk_super,
  output logic [$clog2(ENTRIES)-1:0] lk_idx,

  // ---- invalidate one entry (used for rule D4: A/D fail -> re-walk) ----
  input  logic        inv_v,
  input  logic [$clog2(ENTRIES)-1:0] inv_idx,

  // ---- fill (from walker) ----
  input  logic        fill_v,
  input  logic [19:0] fill_vpn,
  input  logic [8:0]  fill_asid,
  input  logic        fill_super,
  input  pte_t        fill_pte,

  // ---- sfence.vma ----
  input  logic        sf_v,
  input  logic        sf_va_all,                  // rs1 == x0
  input  logic        sf_asid_all,                // rs2 == x0
  input  logic [19:0] sf_vpn,
  input  logic [8:0]  sf_asid
);

  localparam int IDXW = $clog2(ENTRIES);

  typedef struct packed {
    logic        v;
    logic        super;
    logic        g;
    logic [8:0]  asid;
    logic [19:0] vpn;
    logic [21:0] ppn;
    logic        u, x, w, r, a, d;
  } ent_t;

  ent_t ent [ENTRIES];
  logic [IDXW-1:0] rr;                            // round-robin victim pointer

  // ---------------- lookup ----------------
  logic [ENTRIES-1:0] match;
  always_comb begin
    for (int i = 0; i < ENTRIES; i++) begin
      match[i] = ent[i].v
              && (ent[i].g || ent[i].asid == cur_asid)
              && (ent[i].super ? (ent[i].vpn[19:10] == lk_vpn[19:10])
                               : (ent[i].vpn        == lk_vpn));
    end
  end

  always_comb begin
    lk_hit   = 1'b0;
    lk_idx   = '0;
    lk_super = 1'b0;
    lk_pte   = '0;
    lk_ppn   = '0;
    for (int i = 0; i < ENTRIES; i++) begin
      if (match[i]) begin                         // formal proves at most one matches
        lk_hit      = 1'b1;
        lk_idx      = IDXW'(i);
        lk_super    = ent[i].super;
        lk_ppn      = ent[i].super ? {ent[i].ppn[21:10], lk_vpn[9:0]} : ent[i].ppn;
        lk_pte.ppn1 = lk_ppn[21:10];
        lk_pte.ppn0 = lk_ppn[9:0];
        lk_pte.d = ent[i].d; lk_pte.a = ent[i].a; lk_pte.g = ent[i].g;
        lk_pte.u = ent[i].u; lk_pte.x = ent[i].x; lk_pte.w = ent[i].w;
        lk_pte.r = ent[i].r; lk_pte.v = 1'b1;
      end
    end
  end

  // ---------------- fill target selection ----------------
  logic [IDXW-1:0] fill_idx;
  logic            fill_exists;
  always_comb begin
    fill_idx    = rr;
    fill_exists = 1'b0;
    for (int i = 0; i < ENTRIES; i++) begin
      if (ent[i].v && ent[i].vpn == fill_vpn && ent[i].asid == fill_asid
          && ent[i].super == fill_super) begin
        fill_idx    = IDXW'(i);
        fill_exists = 1'b1;
      end
    end
  end

  // ---------------- sfence match per entry ----------------
  logic [ENTRIES-1:0] sf_hit;
  always_comb begin
    for (int i = 0; i < ENTRIES; i++) begin
      sf_hit[i] = ent[i].v
               && (sf_va_all   || (ent[i].super ? (ent[i].vpn[19:10] == sf_vpn[19:10])
                                                : (ent[i].vpn        == sf_vpn)))
               && (sf_asid_all || ent[i].g || ent[i].asid == sf_asid); // over-flush globals: legal
    end
  end

  // ---------------- state update ----------------
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      for (int i = 0; i < ENTRIES; i++) ent[i] <= '0;
      rr <= '0;
    end else begin
      if (inv_v) ent[inv_idx].v <= 1'b0;
      if (sf_v) begin
        for (int i = 0; i < ENTRIES; i++) if (sf_hit[i]) ent[i].v <= 1'b0;
      end
      if (fill_v) begin                           // core must not assert sf_v and fill_v together
        ent[fill_idx] <= '{v: 1'b1, super: fill_super, g: fill_pte.g, asid: fill_asid,
                           vpn: fill_vpn, ppn: {fill_pte.ppn1, fill_pte.ppn0},
                           u: fill_pte.u, x: fill_pte.x, w: fill_pte.w, r: fill_pte.r,
                           a: fill_pte.a, d: fill_pte.d};
        if (!fill_exists) rr <= rr + 1'b1;
      end
    end
  end

endmodule
```
**Check yourself:** `ENTRIES` a power of two makes `rr + 1` wrap naturally. For non-power-of-two add a wrap compare.

### T3.3 sfence forms cheat-table

| `sfence.vma rs1, rs2` | Meaning | Ports |
|---|---|---|
| `x0, x0` | Flush everything | `sf_va_all=1, sf_asid_all=1` |
| `rs1, x0` | One VA, all ASIDs | `sf_va_all=0, sf_asid_all=1` |
| `x0, rs2` | All VAs, one ASID | `sf_va_all=1, sf_asid_all=0` |
| `rs1, rs2` | One VA, one ASID | both 0 |

(The spec says globals aren't affected when `rs2≠x0`; flushing extra is legal. Re-read the spec paragraph and decide whether you want exact or conservative; document it.)

### T3.4 `sv32_ptw.sv` (complete)

```systemverilog
module sv32_ptw
  import sv32_pkg::*;
(
  input  logic        clk,
  input  logic        rst_n,
  input  logic        kill,                 // sfence / trap: abort walk, produce no response

  input  logic        req_valid,
  output logic        req_ready,
  input  logic [31:0] req_va,
  input  logic [21:0] satp_ppn,

  // memory port (34-bit physical byte address; the core truncates/range-checks)
  output logic        mem_req_valid,
  input  logic        mem_req_ready,
  output logic [33:0] mem_req_addr,
  input  logic        mem_rsp_valid,        // data arrives >= 1 cycle after grant
  input  logic [31:0] mem_rsp_data,

  output logic        resp_valid,           // 1-cycle pulse
  output logic        resp_fault,
  output logic        resp_super,
  output pte_t        resp_pte
);

  typedef enum logic [2:0] {S_IDLE, S_REQ1, S_WAIT1, S_REQ0, S_WAIT0, S_RESP} state_e;
  state_e st, st_n;

  logic [31:0] va_q;
  logic [21:0] satp_q;
  pte_t        pte_q;
  logic        fault_q, super_q;

  pte_t rsp_pte;
  assign rsp_pte = pte_t'(mem_rsp_data);

  function automatic logic pte_invalid(pte_t p); return !p.v || (!p.r && p.w); endfunction
  function automatic logic pte_leaf   (pte_t p); return p.r || p.x;            endfunction

  // ---------- next state + outputs ----------
  always_comb begin
    st_n          = st;
    mem_req_valid = 1'b0;
    mem_req_addr  = '0;
    req_ready     = (st == S_IDLE);
    resp_valid    = (st == S_RESP) && !kill;

    unique case (st)
      S_IDLE : if (req_valid) st_n = S_REQ1;

      S_REQ1 : begin
        mem_req_valid = 1'b1;
        mem_req_addr  = {satp_q, va_q[31:22], 2'b00};          // root + VPN1*4
        if (mem_req_ready) st_n = S_WAIT1;
      end

      S_WAIT1: if (mem_rsp_valid) begin
        if (pte_invalid(rsp_pte) || pte_leaf(rsp_pte)) st_n = S_RESP; // fault or superpage leaf
        else                                           st_n = S_REQ0; // pointer
      end

      S_REQ0 : begin
        mem_req_valid = 1'b1;
        mem_req_addr  = {pte_q.ppn1, pte_q.ppn0, va_q[21:12], 2'b00}; // next table + VPN0*4
        if (mem_req_ready) st_n = S_WAIT0;
      end

      S_WAIT0: if (mem_rsp_valid) st_n = S_RESP;

      S_RESP : st_n = S_IDLE;
      default: st_n = S_IDLE;
    endcase
  end

  // ---------- registers ----------
  always_ff @(posedge clk) begin
    if (!rst_n || kill) begin
      st <= S_IDLE;
    end else begin
      st <= st_n;
      unique case (st)
        S_IDLE : if (req_valid) begin
                   va_q <= req_va; satp_q <= satp_ppn; fault_q <= 1'b0; super_q <= 1'b0;
                 end
        S_WAIT1: if (mem_rsp_valid) begin
                   pte_q   <= rsp_pte;
                   fault_q <= pte_invalid(rsp_pte)
                           || (pte_leaf(rsp_pte) && rsp_pte.ppn0 != 10'd0); // misaligned superpage
                   super_q <= pte_leaf(rsp_pte);
                 end
        S_WAIT0: if (mem_rsp_valid) begin
                   pte_q   <= rsp_pte;
                   fault_q <= pte_invalid(rsp_pte) || !pte_leaf(rsp_pte);   // non-leaf at L0
                 end
        default: ;
      endcase
    end
  end

  assign resp_fault = fault_q;
  assign resp_super = super_q;
  assign resp_pte   = pte_q;

endmodule
```
Walk-order sanity: **L1 address** = `{satp.ppn[21:0], VPN1[9:0], 2'b00}` (34 bits). **L0 address** = `{pte.ppn1[11:0], pte.ppn0[9:0], VPN0[9:0], 2'b00}` (34 bits).

### T3.5 `sv32_mmu_top` flow (skeleton you complete)

```
for each port P in {I, D}:
  eff_prv   = (P==D && mprv) ? mpp : priv
  bypass    = (satp.mode==0) || (eff_prv==M)
  if bypass:                 pa = va, no fault
  else:
    tlb_hit, pte, ppn = TLB_P.lookup(vpn, asid)
    if tlb_hit:
       if perm_ok(pte, acc, eff_prv, sum, mxr):      pa = {ppn, va[11:0]}  (done)
       elif only_ad_fail(...):                        TLB_P.invalidate(idx); treat as MISS (re-walk)
       else:                                          fault(cause(acc), tval=va)
    else (miss):
       raise walk request {requester=P, va, acc}; stall P
walker response for requester P:
   if resp_fault:                                    fault(cause(acc))
   else TLB_P.fill(...); next cycle lookup hits and the same logic decides perm/fault
sfence_valid: TLBs flush by form; walker.kill = 1 (generation++ so late responses are dropped)
```
PA width: `PA_W` parameter (default 32). With `PA_W<34`, a computed PA with non-zero upper bits is out of range → raise the page fault (document this simplification vs an access-fault).

### T3.6 Round-robin arbiter sketch
```systemverilog
// D priority, I otherwise. One walk at a time. Hold grant until walker resp/kill.
always_ff @(posedge clk) begin
  if (!rst_n) busy <= 1'b0;
  else if (!busy && (d_req || i_req)) begin busy <= 1'b1; who <= d_req ? D : I; end
  else if (resp_valid || kill)        busy <= 1'b0;
end
```
Add a bounded-wait assertion: *if I requests and D keeps requesting, I is served within N cycles* (switch to oldest-first or alternate after K consecutive D grants).

---

## T4 — Simulating (Verilator + waveforms)

### T4.1 Lint
```bash
verilator --lint-only -Wall -sv rtl/pkg/sv32_pkg.sv rtl/mmu/*.sv --top-module sv32_mmu_top
```

### T4.2 SystemVerilog testbench (quick directed tests)
```systemverilog
module tb;
  import sv32_pkg::*;
  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  // instantiate DUT, drive inputs
  initial begin
    $dumpfile("wave.fst"); $dumpvars(0, tb);
    repeat (4) @(posedge clk);
    rst_n = 1;
    // ... stimulus ...
    @(posedge clk);
    if (result !== 22'h80200) begin $display("FAIL"); $fatal(1); end
    $display("PASS"); $finish;
  end
endmodule
```
Build and run (Verilator 5):
```bash
verilator --binary --timing --trace-fst -Wall -Wno-fatal \
  -sv rtl/pkg/sv32_pkg.sv rtl/mmu/sv32_tlb.sv tb/tb_tlb.sv --top-module tb
./obj_dir/Vtb
gtkwave wave.fst
```
Clean rebuild rule: `rm -rf obj_dir` before runs you intend to trust.

### T4.3 Reading waveforms
Add to GTKWave: `clk`, `st` (enum names), `req_valid`, `mem_req_valid/addr`, `mem_rsp_valid/data`, `resp_*`, TLB `match`, `lk_hit`. A walk should look like: `S_IDLE → S_REQ1 (addr) → S_WAIT1 → S_REQ0 → S_WAIT0 → S_RESP`. Anything else is your bug.

### T4.4 Self-checking testbench habits
- Drive inputs on the clock edge with `<=` (or after `#1`) to avoid races.
- Check with `!==` so `X`s fail.
- Print seed and a compact repro line on failure.

---

## T5 — SystemVerilog Assertions (SVA)

### T5.1 Immediate vs concurrent
```systemverilog
// Immediate: checked when the statement executes (inside procedural code)
always_ff @(posedge clk) assert (!(qacc && qden));

// Concurrent: temporal, sampled on a clock
a_name: assert property (@(posedge clk) disable iff (!rst_n)
          req |-> ##[1:4] resp);
```

### T5.2 Operators you need
| Operator | Meaning |
|---|---|
| `a \|-> b` | If `a` true now, `b` true **same cycle** |
| `a \|=> b` | If `a` true now, `b` true **next cycle** |
| `##N` / `##[1:5]` | Delay of N / 1 to 5 cycles |
| `$past(x)` / `$past(x,2)` | Value 1 / 2 cycles ago |
| `$rose(x)`, `$fell(x)`, `$stable(x)` | Edge/stability |
| `$onehot0(x)`, `$onehot(x)` | At most one / exactly one bit set |
| `disable iff (!rst_n)` | Ignore during reset |
| `s_eventually` | Liveness (strong); simulation usually uses bounded `##[1:N]` instead |

### T5.3 Properties for this project (concurrent form, for simulation/commercial tools)

```systemverilog
// walker: at most one outstanding walk, response always comes within N cycles
a_ptw_resp_bounded: assert property (@(posedge clk) disable iff (!rst_n || kill)
    (req_valid && req_ready) |-> ##[1:MAXLAT] resp_valid);

// no TLB fill on a faulting walk
a_no_fill_on_fault: assert property (@(posedge clk) disable iff (!rst_n)
    (resp_valid && resp_fault) |-> !fill_v);

// misaligned superpage always faults
a_misaligned_super: assert property (@(posedge clk) disable iff (!rst_n)
    (resp_valid && resp_super && resp_pte.ppn0 != 0) |-> resp_fault);

// two TLB entries never match the same lookup
a_tlb_no_dup: assert property (@(posedge clk) disable iff (!rst_n)
    $onehot0(match));

// memory request payload stable while waiting for grant
a_req_stable: assert property (@(posedge clk) disable iff (!rst_n)
    (mem_req_valid && !mem_req_ready) |=> (mem_req_valid && $stable(mem_req_addr)));
```

### T5.4 `cover` and `assume`
- `cover property (...)`: "show me a trace where this happens". Use to prove reachability and rule out vacuous asserts.
- `assume property (...)`: constrain **inputs** (environment). Never `assume` something your design is supposed to guarantee.

### T5.5 Portability: which tool understands what
| Tool | Immediate assert | Concurrent `assert property` |
|---|---|---|
| Yosys/SymbiYosys (free frontend) | Yes | Very limited subset, so **write as immediate asserts in clocked blocks** |
| Verilator 5.x | Yes | Partial; fine for simple `\|->`/`\|=>`/`$past`, check your pinned version's behaviour |
| Commercial (JasperGold/VC Formal) | Yes | Yes |

**Strategy:** write formal checks in portable *immediate-assert + past-valid flag* style (T6.3) and mirror the important ones as concurrent properties in `sva/` for simulation and for readers who know SVA.

### T5.6 `bind` (add assertions without touching RTL)
```systemverilog
module sv32_ptw_sva (input logic clk, rst_n, kill, req_valid, req_ready, resp_valid, ...);
  // properties here
endmodule

bind sv32_ptw sv32_ptw_sva u_sva (.*);   // .* connects same-named signals
```

---

## T6 — Formal verification with SymbiYosys

### T6.1 Mental model
The solver explores **all** input sequences up to a depth (BMC), or proves a property holds for **all** depths by induction (`prove`). Output is either "PASS" or a **counterexample waveform** (`.vcd`) showing the exact sequence that breaks your assert.

### T6.2 `.sby` file (example for the permission block)

```ini
[tasks]
bmc
prove
cover

[options]
bmc:   mode bmc
bmc:   depth 20
prove: mode prove
prove: depth 30
cover: mode cover
cover: depth 40

[engines]
smtbmc yices          # or: smtbmc boolector / z3 (check what's in your OSS CAD Suite)

[script]
read -formal -sv sv32_pkg.sv
read -formal -sv perm_formal.sv
prep -top perm_formal

[files]
../rtl/pkg/sv32_pkg.sv
perm_formal.sv
```
Run: `sby -f perm.sby prove` (and `cover`). Results land in `perm_prove/` with `PASS`/`FAIL` and traces.

### T6.3 Formal wrapper style (immediate asserts, portable)

```systemverilog
// tlb_formal.sv
module tlb_formal;
  import sv32_pkg::*;
  localparam int ENTRIES = 2;

  (* gclk *) reg clk;                              // free-running global clock
  reg rst_n;
  // free inputs: leave as unconstrained wires; the solver picks any values
  wire [19:0] lk_vpn; wire [8:0] cur_asid;
  wire fill_v, sf_v, sf_va_all, sf_asid_all, inv_v; /* ... */

  // DUT
  sv32_tlb #(.ENTRIES(ENTRIES)) dut (.clk(clk), .rst_n(rst_n), /* ... */);

  // ---- reset behaviour ----
  reg f_past_valid = 1'b0;
  always @(posedge clk) f_past_valid <= 1'b1;
  initial assume (!rst_n);                         // start in reset
  always @(posedge clk) if (!f_past_valid) assume (!rst_n);

  // ---- environment assumptions (inputs only!) ----
  always @(*) assume (!(sf_v && fill_v));          // core never does both in one cycle

  // ---- properties ----
  always @(posedge clk) if (f_past_valid && rst_n) begin
    assert ($onehot0(dut.match));                  // no duplicate matches
  end

  // tracked-entry proof: pick ONE symbolic page and prove the entry returns what was filled
  (* anyconst *) wire [19:0] f_vpn;
  (* anyconst *) wire [8:0]  f_asid;
  // ... remember the last fill for (f_vpn, f_asid) and assert a later hit returns the same PPN/flags
  // ... assert after sf_v covering (f_vpn,f_asid) no hit occurs until a new fill
endmodule
```
Notes: `(* anyconst *)` = a constant the solver chooses (any value, fixed for the whole trace). `(* anyseq *)` = changes every cycle. This is how you prove "for ALL pages" with a tiny state.

### T6.4 k-induction and helper invariants
- `mode prove` needs the property to be **inductive**: if it fails with "induction step", the solver found an *unreachable-but-allowed* state that breaks it. Fix by adding a helper `assert` that excludes that state (e.g., "`rr` always `< ENTRIES`", "walker state `S_RESP` implies `fault_q`/`super_q` consistent with `pte_q`"), proving that helper too, then the main one.
- If it won't close in reasonable time: reduce parameters, abstract data, or report bounded results honestly ("BMC depth 30 PASS; unbounded for control FSM only").

### T6.5 Cover and anti-vacuity
```systemverilog
always @(posedge clk) if (rst_n) begin
  cover (resp_valid && !resp_fault && resp_super);       // L1 superpage walk happens
  cover (resp_valid && !resp_fault && !resp_super);      // L0 walk happens
  cover (resp_valid && resp_fault);                      // a fault happens
  cover (lk_hit && fill_v);                              // fill while hit possible
end
```
Run the `cover` task; every cover must produce a trace. If one is unreachable, your assumptions are too strong (or the logic is dead).

### T6.6 If Yosys can't parse your SV (packages, structs, enums)
1. Try the **yosys-slang** plugin shipped in OSS CAD Suite (`plugin -i slang` then `read_slang ...` in `[script]`).
2. Or keep a `formal/flat/` copy with plain `logic` vectors and `localparam` constants.
3. Never silently change the RTL under proof: generate the flattened copy by script and diff it in CI.

### T6.7 Formal properties to write (checklist)
`perm` exhaustive equality · TLB: no dup match / hit correct (anyconst) / flush completeness / ASID isolation · PTW: ≤2 reads, one walk at a time, correct fault codes, no fill on fault, misaligned super faults, `kill` returns to IDLE with no response · Arb: no starvation within bound, mutual exclusion · Top: no PA produced when fault, bypass only in bare/M-mode.

---


## T7 — cocotb, PyUVM and pyvsc coverage

### T7.1 cocotb basics (cocotb 2.0 style)

- A **test** is an `async def` decorated with `@cocotb.test()`. It drives `dut.<signal>.value = ...` and waits with `await RisingEdge(dut.clk)`.
- Reading `dut.sig.value` right after `await RisingEdge` gives the value from **before** that edge's updates (what the flop "saw"). Use `int(dut.sig.value)`.
- Python runs next to the simulator; the DUT is Verilator (or Icarus).

`tb/pyuvm/test_ptw_cocotb.py`:

```python
import random
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles
from model.sv32_model import walk, bits
from model.pt_gen import build

async def mem_slave(dut, mem):
    """Serves the walker's memory port: random grant, 1-3 cycle read latency."""
    pending = None
    dut.mem_req_ready.value = 0
    dut.mem_rsp_valid.value = 0
    while True:
        await RisingEdge(dut.clk)
        v = int(dut.mem_req_valid.value)
        r = int(dut.mem_req_ready.value)
        dut.mem_rsp_valid.value = 0
        if v and r:
            pending = [random.randint(1, 3), int(dut.mem_req_addr.value) & ~3]
        elif pending:
            pending[0] -= 1
            if pending[0] == 0:
                dut.mem_rsp_data.value = mem.get(pending[1], 0)
                dut.mem_rsp_valid.value = 1
                pending = None
        dut.mem_req_ready.value = int(pending is None and random.random() < 0.7)

async def do_walk(dut, va, root_ppn):
    dut.req_va.value = va
    dut.satp_ppn.value = root_ppn
    dut.req_valid.value = 1
    while True:                                   # wait for the handshake edge
        await RisingEdge(dut.clk)
        if int(dut.req_ready.value):
            break
    dut.req_valid.value = 0
    while True:                                   # wait for the 1-cycle response
        await RisingEdge(dut.clk)
        if int(dut.resp_valid.value):
            return dict(fault=int(dut.resp_fault.value),
                        sup=int(dut.resp_super.value),
                        pte=int(dut.resp_pte.value))

@cocotb.test()
async def random_walks(dut):
    seed = int(cocotb.plusargs.get("SEED", 1)) if hasattr(cocotb, "plusargs") else 1
    rng = random.Random(seed); random.seed(seed)
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0; dut.kill.value = 0; dut.req_valid.value = 0
    await ClockCycles(dut.clk, 4)
    dut.rst_n.value = 1
    for n in range(2000):
        mem, root, vas = build(rng)
        cocotb.start_soon(mem_slave(dut, mem))    # NOTE: restart per table or share one dict
        for va in vas:
            exp = walk(lambda a: mem.get(a & ~3, 0), root, va)
            got = await do_walk(dut, va, root)
            assert got["fault"] == int(exp.fault), f"seed={seed} n={n} va={va:#x} fault exp={exp.fault}"
            if not exp.fault:
                assert got["sup"] == int(exp.super)
                assert got["pte"] == exp.pte
```
Make the memory dict a single shared object that you `clear()`/refill per table instead of starting a new slave coroutine each time (cleaner). Compare `super`/`pte` only when not faulting (the hardware latches them even on faults).

Makefile hook (cocotb 2.0 + Verilator):
```make
SIM ?= verilator
TOPLEVEL_LANG = verilog
VERILOG_SOURCES = $(PWD)/../../rtl/pkg/sv32_pkg.sv $(PWD)/../../rtl/mmu/sv32_ptw.sv
COCOTB_TOPLEVEL = sv32_ptw
COCOTB_TEST_MODULES = test_ptw_cocotb
EXTRA_ARGS += --coverage --trace-fst -Wno-fatal
include $(shell cocotb-config --makefiles)/Makefile.sim
```
(Variable names changed between cocotb 1.x and 2.0 (`TOPLEVEL`/`MODULE` vs `COCOTB_TOPLEVEL`/`COCOTB_TEST_MODULES`). Check against your pinned version.)

### T7.2 PyUVM skeleton

```python
import cocotb
from pyuvm import *
from cocotb.triggers import RisingEdge

class ReqItem(uvm_sequence_item):
    def __init__(self, name="req"):
        super().__init__(name)
        self.va = 0; self.acc = 0; self.prv = 1; self.sum = 0; self.mxr = 0
    def randomize(self, rng):
        self.va  = rng.getrandbits(32) & ~3
        self.acc = rng.randrange(3)
        self.prv = rng.choice([0, 1])
        self.sum = rng.getrandbits(1); self.mxr = rng.getrandbits(1)

class ReqSeq(uvm_sequence):
    async def body(self):
        import random; rng = random.Random(ConfigDB().get(None, "", "SEED"))
        for _ in range(10000):
            item = ReqItem(); await self.start_item(item)
            item.randomize(rng); await self.finish_item(item)

class Driver(uvm_driver):
    def build_phase(self):
        self.dut = ConfigDB().get(self, "", "DUT")
    async def run_phase(self):
        while True:
            item = await self.seq_item_port.get_next_item()
            # drive item onto dut.i_req_* / d_req_*, wait for response
            self.seq_item_port.item_done()

class Monitor(uvm_monitor):
    def build_phase(self):
        self.ap  = uvm_analysis_port("ap", self)
        self.dut = ConfigDB().get(self, "", "DUT")
    async def run_phase(self):
        while True:
            await RisingEdge(self.dut.clk)
            # when a response is observed: self.ap.write(result_item)

class Scoreboard(uvm_component):
    def build_phase(self):
        self.fifo = uvm_tlm_analysis_fifo("fifo", self)
        self.port = self.fifo.analysis_export
    async def run_phase(self):
        while True:
            got = await self.fifo.get()
            # compare to Python model translate(...); self.logger.error(...) on mismatch

class Env(uvm_env):
    def build_phase(self):
        self.seqr = uvm_sequencer("seqr", self)
        self.drv, self.mon, self.sb = Driver("drv", self), Monitor("mon", self), Scoreboard("sb", self)
        ConfigDB().set(None, "*", "DUT", cocotb.top)
    def connect_phase(self):
        self.drv.seq_item_port.connect(self.seqr.seq_item_export)
        self.mon.ap.connect(self.sb.port)

class BaseTest(uvm_test):
    def build_phase(self):
        self.env = Env("env", self)
    async def run_phase(self):
        self.raise_objection()
        await ReqSeq("seq").start(self.env.seqr)
        self.drop_objection()

@cocotb.test()
async def run(dut):
    ConfigDB().set(None, "*", "SEED", 101)
    await uvm_root().run_test("BaseTest")
```
Mapping to SV-UVM (for interviews): `uvm_component` phases `build/connect/run` are the same; `ConfigDB` = `uvm_config_db`; Python BFM code in the driver replaces `virtual interface` + clocking blocks; `uvm_tlm_analysis_fifo` is the same class as in SV; factory overrides exist (`uvm_factory().set_type_override_by_type`).

### T7.3 pyvsc covergroup (check signatures against pyvsc 0.9.4 docs)

```python
import vsc

@vsc.covergroup
class WalkCg(object):
    def __init__(self):
        self.with_sample(dict(
            outcome=vsc.bit_t(3),   # 0 leaf4k,1 leaf4m,2 inv_l1,3 inv_l0,4 misaligned,5 wnr,6 nonleaf_l0
            acc=vsc.bit_t(2),       # 0 fetch 1 load 2 store
            prv=vsc.bit_t(2),       # 0 U, 1 S
            sum_=vsc.bit_t(1),
            mxr=vsc.bit_t(1),
        ))
        self.cp_out = vsc.coverpoint(self.outcome, bins=dict(
            leaf4k=vsc.bin(0), leaf4m=vsc.bin(1), inv_l1=vsc.bin(2), inv_l0=vsc.bin(3),
            misaligned=vsc.bin(4), wnr=vsc.bin(5), nonleaf_l0=vsc.bin(6)))
        self.cp_acc = vsc.coverpoint(self.acc, bins=dict(fetch=vsc.bin(0), load=vsc.bin(1), store=vsc.bin(2)))
        self.cp_prv = vsc.coverpoint(self.prv, bins=dict(u=vsc.bin(0), s=vsc.bin(1)))
        self.x_out_acc = vsc.cross([self.cp_out, self.cp_acc])
        self.x_acc_prv_sum = vsc.cross([self.cp_acc, self.cp_prv,
            vsc.coverpoint(self.sum_, bins=dict(off=vsc.bin(0), on=vsc.bin(1)))])

cg = WalkCg()
cg.sample(outcome=0, acc=1, prv=1, sum_=0, mxr=0)     # call from the scoreboard
# at end: vsc.report_coverage(details=True); vsc.write_coverage_db("cov_seed101.xml")
```
Coverage that's *hard to hit* tells you what your random generator is missing. Add directed sequences, don't just widen constraints blindly.

### T7.4 Seeds and reproducibility
Every run prints `SEED=<n>`; a failure message includes seed + test index + the VA/table summary; keep `make repro SEED=103 N=1742`.

---

## T8 — Python golden model (complete)

`model/sv32_model.py`:

```python
from dataclasses import dataclass

PAGE = 4096
V, R, W, X, U, G, A, D = 1, 2, 4, 8, 16, 32, 64, 128     # PTE flag bits [7:0]
PRV_U, PRV_S, PRV_M = 0, 1, 3
CAUSE = {"fetch": 12, "load": 13, "store": 15}

def bits(x, hi, lo):
    return (x >> lo) & ((1 << (hi - lo + 1)) - 1)

@dataclass
class Walk:
    fault: bool
    super: bool = False
    pte: int = 0
    reads: int = 0

def walk(read32, root_ppn, va):
    """Structural walk only: validity, leaf/pointer, alignment. No permission check."""
    vpn = (bits(va, 21, 12), bits(va, 31, 22))          # (vpn0, vpn1)
    a = root_ppn * PAGE
    reads = 0
    for lvl in (1, 0):
        pte = read32(a + vpn[lvl] * 4); reads += 1
        v, r, w, x = pte & V, pte & R, pte & W, pte & X
        if not v or (not r and w):
            return Walk(True, pte=pte, reads=reads)
        if r or x:                                       # leaf
            if lvl == 1 and bits(pte, 19, 10) != 0:      # misaligned superpage
                return Walk(True, True, pte, reads)
            return Walk(False, lvl == 1, pte, reads)
        if lvl == 0:                                     # pointer at last level
            return Walk(True, pte=pte, reads=reads)
        a = bits(pte, 31, 10) * PAGE                     # next table

def perm_ok(pte, acc, prv, sum_, mxr):
    u = bool(pte & U)
    if prv == PRV_U:  ok = u
    elif u:           ok = bool(sum_) and acc != "fetch"
    else:             ok = True
    if acc == "fetch":   ok = ok and bool(pte & X)
    elif acc == "load":  ok = ok and bool((pte & R) or (mxr and (pte & X)))
    else:                ok = ok and bool(pte & W)
    ok = ok and bool(pte & A)                            # Svade
    if acc == "store":   ok = ok and bool(pte & D)
    return ok

def translate(read32, satp, va, acc, prv, sum_=0, mxr=0):
    """Returns dict(fault, cause, pa). 'prv' is the EFFECTIVE privilege."""
    mode = bits(satp, 31, 31)
    if mode == 0 or prv == PRV_M:
        return dict(fault=False, cause=None, pa=va)
    w = walk(read32, bits(satp, 21, 0), va)
    if w.fault or not perm_ok(w.pte, acc, prv, sum_, mxr):
        return dict(fault=True, cause=CAUSE[acc], pa=None)
    ppn1, ppn0 = bits(w.pte, 31, 20), bits(w.pte, 19, 10)
    if w.super:
        pa = (ppn1 << 22) | (bits(va, 21, 12) << 12) | bits(va, 11, 0)
    else:
        pa = (ppn1 << 22) | (ppn0 << 12) | bits(va, 11, 0)
    return dict(fault=False, cause=None, pa=pa)
```

`model/pt_gen.py` (sparse random tables):

```python
from model.sv32_model import PAGE, V, R, W, X, U, G, A, D

def mk_pte(ppn22, flags):
    return ((ppn22 & 0x3FFFFF) << 10) | (flags & 0xFF)

def rand_flags(rng):
    return rng.getrandbits(8)                  # includes illegal combos on purpose

def build(rng, k=8):
    mem, root, next_l0 = {}, 0x80010, 0x80011
    l0_of, vas = {}, []
    for _ in range(k):
        vpn1, vpn0 = rng.randrange(8), rng.randrange(16)
        va = (vpn1 << 22) | (vpn0 << 12) | rng.randrange(0, 4096, 4)
        vas.append(va)
        a1 = root * PAGE + vpn1 * 4
        if a1 not in mem:
            kind = rng.choice(["ptr", "ptr", "ptr", "super", "badsuper", "inv", "wnr"])
            if kind == "ptr":
                l0_of[vpn1] = next_l0; mem[a1] = mk_pte(next_l0, V); next_l0 += 1
            elif kind == "super":
                mem[a1] = mk_pte(rng.randrange(1, 1024) << 10, rand_flags(rng) | V | R)
            elif kind == "badsuper":
                mem[a1] = mk_pte((rng.randrange(1, 1024) << 10) | rng.randrange(1, 1024), V | R | A)
            elif kind == "wnr":
                mem[a1] = mk_pte(0x80100, V | W)
            else:
                mem[a1] = 0
        if vpn1 in l0_of:
            a0 = l0_of[vpn1] * PAGE + vpn0 * 4
            mem.setdefault(a0, mk_pte(rng.randrange(0x80000, 0x80100), rand_flags(rng)))
    return mem, root, vas
```
Extend: random ASID/global flags, multiple tables per run, A/D patterns weighted so both set/unset appear often.

**Rule:** the model is validated against Spike (Phase 1) *before* it judges the RTL.

---

## T9 — RISC-V privileged architecture for the MMU

### T9.1 Privilege levels
`U` (user, 00) < `S` (supervisor, 01) < `M` (machine, 11). Reset into M. Paging applies to U and S (and to M data accesses when `MPRV=1`).

### T9.2 `mstatus` bits you need (RV32)

| Bit | Name | Meaning |
|---|---|---|
| 1 | SIE | S-mode interrupt enable |
| 3 | MIE | M-mode interrupt enable |
| 5 | SPIE | SIE before trap |
| 7 | MPIE | MIE before trap |
| 8 | SPP | Previous privilege for S traps (0=U, 1=S) |
| 12:11 | MPP | Previous privilege for M traps |
| 17 | MPRV | Loads/stores use MPP's privilege + translation |
| 18 | SUM | S-mode may access U pages (loads/stores only) |
| 19 | MXR | Loads may read execute-only pages |

`sstatus` is a **restricted view** of `mstatus` (SIE, SPIE, SPP, SUM, MXR…). Writing `sstatus` must not change M-only bits.

### T9.3 Trap entry (hardware pseudocode)

```
on exception (cause, tval) at instruction PC while in priv P:
  if P != M and medeleg[cause]:           # delegated to S
      sepc = PC; scause = cause; stval = tval
      SPP = (P==S); SPIE = SIE; SIE = 0
      priv = S; PC = stvec (base, direct mode)
  else:
      mepc = PC; mcause = cause; mtval = tval
      MPP = P; MPIE = MIE; MIE = 0
      priv = M; PC = mtvec
  # younger instructions flushed; the faulting instruction has no architectural effect
```
`medeleg[11]` (ecall from M) is hardwired 0: traps from M never go to S.

### T9.4 Returns
```
sret: priv = SPP ? S : U; SIE = SPIE; SPIE = 1; SPP = U; PC = sepc
mret: priv = MPP;         MIE = MPIE; MPIE = 1; MPP = U; if priv != M: MPRV = 0; PC = mepc
```

### T9.5 Page-fault causes & `tval`
| Cause | Meaning | `xtval` |
|---|---|---|
| 12 | Instruction page fault | faulting **fetch VA** |
| 13 | Load page fault | faulting **data VA** |
| 15 | Store/AMO page fault | faulting **data VA** |
Page faults for instructions are taken at the instruction (`xepc` = that PC).

### T9.6 `satp` and `sfence.vma`
- `satp = {MODE[31], ASID[30:22], PPN[21:0]}`. MODE=1 → Sv32. Writing `satp` changes the address space immediately for subsequent instructions; software normally follows with `sfence.vma`.
- `sfence.vma rs1, rs2`: see T3.3. Executing it makes earlier page-table *stores* visible to later translations (so your pipeline must complete older stores/walks, flush younger instructions).

### T9.7 Svade
If the leaf PTE has `A=0`, or `D=0` for a store, hardware raises a **page fault**; software sets the bit. Your rule D4 (re-walk on A/D failure at a TLB hit) makes this robust against stale cached copies.

### T9.8 Instruction decode additions
`sfence.vma` = opcode `SYSTEM (1110011)`, funct3 `000`, funct7 `0001001`, `rs1`, `rs2`, rd=0. `sret` = `0x10200073`. `mret` = `0x30200073`. `wfi` = `0x10500073` (optional).

### T9.9 CSR access rules
`csrrw/csrrs/csrrc` read-modify-write semantics; `csrrs/csrrc` with `rs1=x0` must not write (so reading read-only CSRs is legal); CSR address bits `[9:8]` encode the minimum privilege (00=U, 01=S, 11=M); access from lower privilege → illegal instruction.

---


## T10 — Bare-metal C and assembly for paging

### T10.1 Toolchain flags (your known-good set)
```bash
riscv32-unknown-elf-gcc -march=rv32im_zicsr -mabi=ilp32 -O1 -ffreestanding -nostdlib -fno-builtin \
  -Wno-implicit-function-declaration -T link_mmu.ld -o t_x.elf crt0_mmu.S pt_build.c trap_s.S trap_s.c tests/t_x.c
riscv32-unknown-elf-objcopy -O binary t_x.elf t_x.bin
riscv32-unknown-elf-objdump -d t_x.elf > t_x.dis        # always read the disassembly of tricky tests
```
`-fno-builtin` saved you before (GCC turned your own `memset` into a self-call).

### T10.2 `link_mmu.ld`
```ld
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 128K }
SECTIONS {
  .text   : { *(.text.init) *(.text*) } > RAM
  .rodata : { *(.rodata*) }             > RAM
  .data   : { *(.data*) }               > RAM
  .bss    : { . = ALIGN(4); __bss_start = .; *(.bss*) *(COMMON) . = ALIGN(4); __bss_end = .; } > RAM
  . = ALIGN(4096);
  __pt_start = .;            /* page tables live here, page-aligned */
  .pagetables (NOLOAD) : { *(.pagetables) . = ALIGN(4096); } > RAM
  . = ALIGN(4096);
  __demand_pool = .;         /* free physical pages for the demand-paging demo */
  . += 16K;
  __stack_top = ORIGIN(RAM) + LENGTH(RAM);
}
```

### T10.3 `crt0_mmu.S` (M-mode boot → S-mode)
```asm
    .section .text.init
    .globl _start
_start:
    la   sp, __stack_top
    la   t0, m_trap
    csrw mtvec, t0
    # delegate instr/load/store page faults (12, 13, 15) + ecall-from-U (8) + ecall-from-S (9) to S
    li   t0, (1<<12)|(1<<13)|(1<<15)|(1<<8)|(1<<9)
    csrw medeleg, t0
    # MPP = S (01)
    li   t0, 0x1800
    csrc mstatus, t0
    li   t0, 0x0800
    csrs mstatus, t0
    # S-mode trap vector + scratch stack for the S trap handler
    la   t0, s_trap_entry
    csrw stvec, t0
    la   t0, __s_trap_stack_top
    csrw sscratch, t0
    # clear .bss (uses explicit loop; no libc)
    la   t0, __bss_start
    la   t1, __bss_end
1:  bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:  la   t0, s_main
    csrw mepc, t0
    mret                      # drops to S-mode at s_main (paging still off)

m_trap:                       # unexpected M-mode trap: report and hang
    csrr a0, mcause
    csrr a1, mepc
    csrr a2, mtval
    call m_fatal
3:  j    3b
```

### T10.4 `s_trap_entry` (S-mode handler, saves caller-saved regs)
```asm
    .align 4
    .globl s_trap_entry
s_trap_entry:
    csrrw sp, sscratch, sp          # sp <-> handler stack (sscratch holds it)
    addi  sp, sp, -64
    sw ra,  0(sp);  sw t0,  4(sp);  sw t1,  8(sp);  sw t2, 12(sp)
    sw a0, 16(sp);  sw a1, 20(sp);  sw a2, 24(sp);  sw a3, 28(sp)
    sw a4, 32(sp);  sw a5, 36(sp);  sw a6, 40(sp);  sw a7, 44(sp)
    sw t3, 48(sp);  sw t4, 52(sp);  sw t5, 56(sp);  sw t6, 60(sp)
    csrr a0, scause
    csrr a1, stval
    csrr a2, sepc
    call s_trap_c                   # returns resume PC in a0
    csrw sepc, a0
    lw ra,  0(sp);  lw t0,  4(sp);  lw t1,  8(sp);  lw t2, 12(sp)
    lw a0, 16(sp);  lw a1, 20(sp);  lw a2, 24(sp);  lw a3, 28(sp)
    lw a4, 32(sp);  lw a5, 36(sp);  lw a6, 40(sp);  lw a7, 44(sp)
    lw t3, 48(sp);  lw t4, 52(sp);  lw t5, 56(sp);  lw t6, 60(sp)
    addi  sp, sp, 64
    csrrw sp, sscratch, sp          # restore user sp, re-arm sscratch
    sret
```
(If the faulting code was using `sp` of the *S* world, this swap trick still works because `sscratch` holds a separate handler stack. Reserve `__s_trap_stack_top` in `.bss` or `.pagetables`-free RAM, identity-mapped.)

### T10.5 `pt_build.c`
```c
#include <stdint.h>
#define PTE_V (1u<<0)
#define PTE_R (1u<<1)
#define PTE_W (1u<<2)
#define PTE_X (1u<<3)
#define PTE_U (1u<<4)
#define PTE_G (1u<<5)
#define PTE_A (1u<<6)
#define PTE_D (1u<<7)

static uint32_t l1[1024]    __attribute__((aligned(4096), section(".pagetables")));
static uint32_t l0[8][1024] __attribute__((aligned(4096), section(".pagetables")));
static int l0_used;

static inline uint32_t mk_pte(uint32_t pa, uint32_t fl) { return ((pa >> 12) << 10) | fl; }

void map_4m(uint32_t va, uint32_t pa, uint32_t fl) {          // pa must be 4 MiB aligned
    l1[va >> 22] = mk_pte(pa, fl | PTE_V);
}
int map_4k(uint32_t va, uint32_t pa, uint32_t fl) {
    uint32_t i1 = va >> 22, i0 = (va >> 12) & 0x3ff;
    if (!(l1[i1] & PTE_V)) {
        if (l0_used >= 8) return -1;
        l1[i1] = mk_pte((uint32_t)l0[l0_used++], PTE_V);       // pointer PTE
    } else if (l1[i1] & (PTE_R | PTE_X)) {
        return -2;                                             // already a superpage
    }
    uint32_t *t = (uint32_t *)((l1[i1] >> 10) << 12);          // identity-mapped, so PA == pointer
    t[i0] = mk_pte(pa, fl | PTE_V);
    return 0;
}
uint32_t root_pa(void) { return (uint32_t)l1; }

static inline void enable_paging(uint32_t asid) {
    uint32_t satp = (1u << 31) | (asid << 22) | (root_pa() >> 12);
    __asm__ volatile("csrw satp, %0\n\tsfence.vma" :: "r"(satp) : "memory");
}
```
Boot identity map for the tests: map RAM (`0x8000_0000` 4 MiB superpage covers your first 4 MiB, enough for 128 KiB RAM) with `R|W|X|A|D`, and the UART's page (4 KiB) as `R|W|A|D`.

### T10.6 `trap_s.c` (page-fault handler for the demo)
```c
#include <stdint.h>
extern uint32_t __demand_pool[];
static uint32_t next_page;                      // simple bump allocator for physical pages
#define DEMAND_BASE 0x40000000u
#define DEMAND_END  0x40010000u

uint32_t s_trap_c(uint32_t scause, uint32_t stval, uint32_t sepc) {
    if ((scause == 13 || scause == 15 || scause == 12) &&
        stval >= DEMAND_BASE && stval < DEMAND_END) {
        uint32_t pa = (uint32_t)__demand_pool + 4096u * next_page++;
        map_4k(stval & ~0xfffu, pa, PTE_R | PTE_W | PTE_A | PTE_D);
        __asm__ volatile("sfence.vma %0, zero" :: "r"(stval) : "memory");
        return sepc;                            // retry the same instruction
    }
    fail(scause, stval, sepc);                  // print over UART, then spin
    return sepc;
}
```

### T10.7 Test skeleton
```c
void s_main(void) {
    build_identity_map();
    enable_paging(1);
    volatile uint32_t *p = (uint32_t *)0x40000010;      // unmapped
    *p = 0x1234abcd;                                    // store page fault → handler maps → retry
    if (*p != 0x1234abcd) fail_test();
    uart_puts("PASS t_demand_paging\n");
    done();
}
```
Write each directed test the same way: **setup → provoke → check scause/stval/sepc → recover or stop → print PASS/FAIL**. Check result codes with the `tohost`/UART convention your lockstep harness already uses.

---

## T11 — Spike reference and lockstep

### T11.1 Running Spike
```bash
spike --isa=rv32im_zicsr --priv=msu -m0x80000000:0x20000 \
      --log-commits -l --instructions=200000 t_x.elf 2> spike.log
```
- `--priv=msu` enables S and U modes (needed for paging; verify the exact flag/ISA spelling with `spike --help` on your build).
- `--log-commits` prints per-instruction register/memory effects; `-l` logs trap events.
- Bound runs with `--instructions=N` (or end via `tohost` if your tests do that).
- Reuse whatever your existing `run_lockstep_pipeline.sh` already does for exit and UART; keep **UART identity-mapped** in paging tests so both sides see the same MMIO behaviour.

### T11.2 What to compare
PC sequence (this automatically shows trap redirects), `rd` writeback values, CSR writes, `sepc/scause/stval` after faults (read them into registers in the test so they appear in the commit log), memory stores.

### T11.3 Configuration traps
- **A/D bits:** make sure the Spike build is in Svade (trap) mode, not hardware A/D update. If it's updating A/D, preset `A=1,D=1` in lockstep tests and use the Python model for A/D fault tests.
- **Physical memory size/PA range:** Spike's PA map must match your 32-bit/128 KiB RAM assumptions; accesses outside RAM become access faults (cause 1/5/7), a different path than page faults.
- **PMP:** none in scope; Spike with no PMP regions permits M/S/U access.

### T11.4 Divergence triage order
1. Is it the same instruction stream until the divergence? (If not: earlier trap/CSR difference.)
2. Compare CSRs first (`mstatus`, `satp`, `scause`, `stval`).
3. Re-run the case in the Python model; if model==Spike≠RTL → RTL bug; if model≠Spike → fix model or config.
4. Reduce: shrink the test (binary search on instructions) before opening waves.

---

## T12 — Tooling: Makefile, CI, Vivado

### T12.1 Top-level Makefile
```make
.PHONY: all lint formal sim lockstep cov mutate_quick clean
SEEDS ?= 101 102 103 104 105

lint:
	verilator --lint-only -Wall -sv rtl/pkg/*.sv rtl/mmu/*.sv --top-module sv32_mmu_top

formal:
	cd formal && for f in perm tlb ptw arb; do sby -f $$f.sby prove || exit 1; done
	cd formal && for f in perm tlb ptw arb; do sby -f $$f.sby cover || exit 1; done

sim:
	for s in $(SEEDS); do $(MAKE) -C tb/pyuvm SEED=$$s || exit 1; done

lockstep:
	bash tb/lockstep/run_lockstep_mmu.sh

cov:
	python3 tb/pyuvm/merge_cov.py && verilator_coverage --annotate cov_annot cov/*.dat

mutate_quick:
	python3 verif/mutation/planted_mutants.py --quick

all: lint formal sim lockstep cov mutate_quick
	@python3 scripts/print_scorecard.py

clean:
	rm -rf obj_dir* sim_* cov/ formal/*_prove formal/*_cover formal/*_bmc
```
Clean-before-trust rule: after changing RTL, `make clean` and compare binary `md5sum` against what the harness actually executes.

### T12.2 GitHub Actions (`.github/workflows/ci.yml`, skeleton)
```yaml
name: ci
on: [push, pull_request]
jobs:
  checks:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with: { python-version: "3.12" }
      - name: Install tools
        run: |
          sudo apt-get update && sudo apt-get install -y verilator gtkwave
          pip install -r requirements.txt          # cocotb, pyuvm, pyvsc pinned
          # OSS CAD Suite: download the pinned release tarball per env/versions.env and add to PATH
      - run: make lint
      - run: make formal
      - run: make sim SEEDS="101"                  # short sim in CI; full seeds locally
```
(`apt` Verilator may be older than your pinned one; build the pinned version or cache it, don't let CI and local differ silently.)

### T12.3 Vivado batch Tcl (`fpga/tcl/build_batch.tcl`)
```tcl
set top   core_mmu_top
set part  xc7a100tcsg324-1
set outdir fpga/runs/run_[clock format [clock seconds] -format %Y%m%d]_v1
file mkdir $outdir

read_verilog -sv [glob rtl/pkg/*.sv rtl/mmu/*.sv rtl/core/*.sv]
read_xdc fpga/xdc/clk.xdc                                    ;# create_clock -period 10 [get_ports clk]

synth_design -top $top -part $part -mode out_of_context
report_utilization -file $outdir/util_synth.rpt
opt_design
place_design
route_design
report_timing_summary -file $outdir/timing.rpt -max_paths 20
report_utilization    -file $outdir/util_route.rpt
report_power          -file $outdir/power.rpt
write_checkpoint -force $outdir/post_route.dcp
```
Run: `vivado -mode batch -source fpga/tcl/build_batch.tcl -log $outdir/vivado.log -nojournal`.
**Memory-safe habits (your 12 GB VM):** synthesize `sv32_mmu_top` OOC first; `set_param general.maxThreads 2`; one run at a time; keep each run in its own dated directory; if you see `EXCEPTION_ACCESS_VIOLATION` in "Cross Boundary and Area Optimization", reduce parallel jobs, close other apps, or try `-flatten_hierarchy rebuilt`.

### T12.4 Reading the timing report
Find **WNS** (worst negative slack; ≥0 means met), **WHS** (hold), then open the worst path: source reg → logic levels → dest reg. TLB critical paths usually are: `lk_vpn` → match compare → priority mux → `perm_ok` → PA → dmem address. Fixes in order: register TLB output; split lookup/permission; fewer entries.

### T12.5 Sweep automation
A Python script loops over `(I_ENTRIES, D_ENTRIES)`, edits a generics file, runs Vivado OOC, parses `util_route.rpt` + `timing.rpt` into `sweep.csv`; a second script runs simulations for cycles/miss rate and merges into the same CSV; Matplotlib plots `entries vs Fmax / LUT / cycles`.

---

## T13 — Mutation testing

### T13.1 Idea
A **mutant** is a copy of your design with one small change (flip a bit, swap `&`/`|`, change a constant). If your tests/proofs still pass on the mutant, it **survived**, which means that bug would go unnoticed. **Kill score = killed / (total − equivalent)**.

### T13.2 MCY (Yosys)
MCY generates mutants of a synthesized netlist and runs *your* test script on each. You supply: (1) a script that reads the design, (2) a `test` that returns pass/fail for a mutant (e.g., a formal check or a short simulation). Start from the examples in the MCY repo (`mcy/examples/`) and read the `config.mcy` format there. Typical flow:
```bash
mcy init
mcy run -j4          # lower -j on your VM
mcy status
```
Tips: run on small blocks (`sv32_perm`, `sv32_tlb`, `sv32_ptw`) separately; use *formal* as the test oracle (fast, strong); cap total mutants (200) if runtime explodes; for each survivor decide: equivalent (explain) or real hole (add assertion/stimulus, re-run).

### T13.3 Hand-planted mutants (scripted, readable, recruiter-friendly)
```python
# verif/mutation/planted_mutants.py
import shutil, subprocess, pathlib, sys

MUTANTS = {
 "M01_skip_A_on_fetch": ("rtl/pkg/sv32_pkg.sv", "ok = ok & p.a;",
                         "ok = (acc == ACC_FETCH) ? ok : (ok & p.a);"),
 "M02_skip_D_on_store": ("rtl/pkg/sv32_pkg.sv", "ok = ok & p.d;", "ok = ok;"),
 "M03_ignore_SUM":      ("rtl/pkg/sv32_pkg.sv", "ok = sum && (acc != ACC_FETCH);",
                         "ok = (acc != ACC_FETCH);"),
 "M04_ignore_MXR":      ("rtl/pkg/sv32_pkg.sv", "(p.r | (mxr & p.x))", "p.r"),
 "M05_no_super_align":  ("rtl/mmu/sv32_ptw.sv", "(pte_leaf(rsp_pte) && rsp_pte.ppn0 != 10'd0)", "1'b0"),
 "M06_sfence_ignores_asid": ("rtl/mmu/sv32_tlb.sv",
                         "(sf_asid_all || ent[i].g || ent[i].asid == sf_asid)", "1'b1"),
 "M10_wrong_store_cause": ("rtl/pkg/sv32_pkg.sv", "default  : return CAUSE_STORE_PF;",
                         "default  : return CAUSE_LOAD_PF;"),
}

def run_suite(workdir):                       # quick suite: formal + short lockstep + standalone
    r = subprocess.run(["make", "-C", workdir, "mutate_check"], capture_output=True, text=True)
    return r.returncode, r.stdout[-2000:]

def main():
    results = []
    for name, (path, old, new) in MUTANTS.items():
        work = pathlib.Path("build/mut") / name
        shutil.rmtree(work, ignore_errors=True)
        shutil.copytree(".", work, ignore=shutil.ignore_patterns("build", ".git", "obj_dir*"))
        f = work / path
        txt = f.read_text()
        assert txt.count(old) == 1, f"{name}: pattern must match exactly once"
        f.write_text(txt.replace(old, new))
        rc, tail = run_suite(str(work))
        results.append((name, "KILLED" if rc != 0 else "SURVIVED", tail.strip().splitlines()[-1:] ))
    for r in results: print(r)
    sys.exit(0 if all(r[1] == "KILLED" for r in results) else 1)

if __name__ == "__main__":
    main()
```
Make the suite record **which** check failed first (formal property name / lockstep test / scoreboard) and put it in the table.

---

## T14 — Debugging playbook (your methodology, written down)

1. **Reproduce deterministically**: seed, test name, binary hash.
2. **Rebuild clean** (`rm -rf obj_dir_*`), confirm zero lint/Verilator warnings you care about, confirm you're running the binary you just built (`md5sum`).
3. **Find the first divergence**, not the last symptom: first differing PC/CSR vs Spike.
4. **Shrink** the program until the bug fits in ~20 instructions.
5. **Targeted trace, not full trace:** per-cycle print of `{pc, state, stall_*, flush_*, tlb_hit, walk_state, mem_req/rsp}` inside a window of cycles around the suspect PC. (Redirect stderr to `/dev/null` otherwise; a per-cycle trace once filled your VM disk.)
6. **Hypothesis → one change → rerun everything** (all regression suites, all configs). Revert if it doesn't fix it; keep a `.bak` of the file you edit.
7. **Distinguish bug classes**: RTL bug vs wrong oracle vs wrong test vs wrong tool config. (Your own history: a "bug" turned out to be a stale binary; another was a linker alignment problem.)
8. **Write the root cause in one paragraph** the moment you find it. This is your war-story material for the README and interviews.
9. **Convert every fixed bug into a permanent regression test** (directed test or formal assertion).
10. **Don't trust a green result you haven't tried to break.** Run the planted mutant that corresponds to the bug you just fixed; it should now be killed.

**Typical MMU bug signatures**
| Symptom | Likely cause |
|---|---|
| Hang on first access after `satp` write | Fetch not serialised; ITLB miss stuck; walker never granted memory port |
| Faulting instruction still wrote memory/reg | Fault detected after commit side effect; store issued before fault check |
| Correct first time, wrong after context switch | Missing ASID compare or `sfence.vma` not flushing |
| Page fault loops forever after OS fixes PTE | Stale TLB entry (A/D) → rule D4 missing |
| `stval` wrong | Used physical or post-ALU value, or captured a cycle late |
| Random mismatch only with muldiv | Walker/stall interaction; forwarding gated during stall |
| Only superpage tests fail | Tag compare on full VPN or PPN merge uses wrong bits |

---

# PART 4 — CHEAT SHEETS

### 4.1 Sv32 bit layouts
```
VA   : [31:22] VPN1 | [21:12] VPN0 | [11:0] offset
PTE  : [31:20] PPN1 | [19:10] PPN0 | [9:8] RSW | [7] D | [6] A | [5] G | [4] U | [3] X | [2] W | [1] R | [0] V
satp : [31] MODE | [30:22] ASID | [21:0] PPN (root table page number)
PA   : up to 34 bits = {PPN1[11:0], PPN0[9:0], offset[11:0]}   (project: PA_W parameter, default 32)
```
PTE type by flags (R = bit 1, W = bit 2, X = bit 3):

| R | W | X | Meaning |
|---|---|---|---|
| 0 | 0 | 0 | Pointer to next-level table |
| 1 | 0 | 0 | Read-only leaf |
| 1 | 1 | 0 | Read/write leaf |
| 0 | 0 | 1 | Execute-only leaf |
| 1 | 0 | 1 | Read/execute leaf |
| 1 | 1 | 1 | Read/write/execute leaf |
| 0 | 1 | x | **Reserved, page fault** |

Level-1 leaf = 4 MiB superpage (PPN0 must be 0). Level-0 leaf = 4 KiB page.

### 4.2 CSR numbers
| CSR | Addr | CSR | Addr |
|---|---|---|---|
| `sstatus` | 0x100 | `mstatus` | 0x300 |
| `stvec` | 0x105 | `medeleg` | 0x302 |
| `sscratch` | 0x140 | `mideleg` | 0x303 |
| `sepc` | 0x141 | `mtvec` | 0x305 |
| `scause` | 0x142 | `mscratch` | 0x340 |
| `stval` | 0x143 | `mepc` | 0x341 |
| `satp` | 0x180 | `mcause` | 0x342 |
| | | `mtval` | 0x343 |

### 4.3 Exception cause codes used here
`2` illegal instruction · `8` ecall from U · `9` ecall from S · `11` ecall from M · `12` instruction page fault · `13` load page fault · `15` store/AMO page fault. (`1/5/7` = access faults, i.e., PA out of range / PMA, not page faults.)

### 4.4 Permission truth (leaf PTE, Svade)
| Access | Needs | Privilege rule |
|---|---|---|
| Fetch | `X=1` | U-mode needs `U=1`; S-mode needs `U=0` (never fetch from U page) |
| Load | `R=1` or (`MXR=1` and `X=1`) | U-mode needs `U=1`; S-mode on `U=1` page needs `SUM=1` |
| Store | `W=1` and `D=1` | same as load |
| All | `A=1` | else page fault (software sets A/D) |

### 4.5 Command cheatsheet
```bash
verilator --lint-only -Wall -sv <files> --top-module <top>      # lint
verilator --binary --timing --trace-fst -sv <files> --top-module tb ; ./obj_dir/Vtb
sby -f x.sby prove | bmc | cover                                 # formal
gtkwave wave.fst                                                 # waves
spike --isa=rv32im_zicsr --priv=msu -m0x80000000:0x20000 --log-commits -l t.elf 2> spike.log
vivado -mode batch -source fpga/tcl/build_batch.tcl -log run.log -nojournal
mcy init && mcy run -j4
make all                                                         # lint+formal+sim+lockstep+cov+mutation
```

### 4.6 "Explain it" cards (interview 30-second answers)
- **What's a TLB?** Small fully-associative cache of recent virtual→physical translations; hit costs ~0 cycles, miss triggers a 2-read table walk.
- **Why separate I and D TLBs?** Parallel fetch and load/store translation without port conflicts, and each can be sized for its access pattern.
- **How is a page fault precise here?** The fault travels with the instruction; trap is taken at commit; younger instructions are flushed; no store/register side effect from the faulting instruction.
- **Why Svade?** Simpler hardware and formal proof; OS sets A/D; I added re-walk-on-A/D-fail so stale TLB entries can't loop forever.
- **What did formal catch that tests missed?** (Fill in from your real counterexamples.)

---

# CLOSING: what to do tomorrow

1. Phase 0 steps 1–3 (repo + pinned tools + core audit).
2. Type in `sv32_model.py` from T8 and run it on a hand-built table until it gives the §1.4 example result (`0x80200ABC`).
3. Write 3 bare-metal probes and make Spike agree with the model.
4. Then `sv32_pkg.sv` + exhaustive `perm_ok` test. Everything else follows the phases in order.
