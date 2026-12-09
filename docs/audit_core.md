# Core audit (B0) — krss-94/riscv-fusion-isolation-pipeline@30fa157

Method: read in full `rtl/csr_file.sv`, `trap_unit.sv`, `hazard_unit.sv`, `decoder.sv`, `core_top_pipelined.sv` (651 lines), and `harness/run_lockstep_pipeline.sh`, `sw/boot/{crt0.s,link_spike.ld}`, tail of `harness/VERIFICATION_LOG.md`. **Nothing was simulated or synthesized in this block** (no Verilator/Spike/riscv-gcc in the audit sandbox). All statements are from reading source; line refs are to commit 30fa157. `pipeline_regs.sv`, `muldiv_iter.sv`, `sim/*` were not read in detail.

## Headline
The core has **no privilege architecture at all**. The S-mode retrofit (B8a/B8b) is the largest item, larger than the roadmap's "High prob / High impact" risk #1 suggests. Several fusion and fetch details also need design changes before paging (see e, c).

## a) Privilege, mstatus, mret, medeleg, sret
- No privilege-level state anywhere. No `mstatus`, `misa`, `medeleg`, `mideleg`, `mie/mip`, `mscratch`, `satp`, or any S-mode CSR.
- Implemented CSRs (`csr_file.sv:32-39`): `mepc 341`, `mcause 342`, `mtval 343`, `mtvec 305` (reset 0x80001000, `:49`), non-standard-use counters `B03/B04/B05` (muldiv/isol/fusion active, read-only), `mcycle B00` read-only. Unimplemented CSR write: silently dropped (`:65`); read: 0 (`:101`).
- Decoder: SYSTEM funct3=000 (ECALL/EBREAK/MRET/SRET/SFENCE.VMA/WFI) → **illegal_instr** (`decoder.sv:116-123`); CSRRWI/SI/CI also illegal. FENCE and unknown opcodes: no-op (`:124`).
- No `mret`, no `sret`, no `ecall`.

## b) How traps work today; commit point
- Only trap source: `ex_illegal_instr` (`trap_unit.sv:19-23`, instantiated `core_top_pipelined.sv:411-416`), taken **in EX**; mcause=2, mepc=ex_pc, mtval=ex_instr, target=mtvec (`:417, :461-463`).
- Redirect: `pc_redirect` → `flush_id` (IF/ID cleared) and `flush_ex` (ID/EX cleared) (`hazard_unit.sv:80-81`). **EX/MEM and MEM/WB have `.clear(1'b0)`** (`core_top_pipelined.sv:485, 594`): the trapping instruction itself advances into MEM as a no-op (illegal decodes with reg_write=0, mem_*=0 so harmless today). Older instructions in MEM/WB drain normally.
- Commit points are split: traps are decided in EX; regfile write in WB (`:634-636`); **CSR software writes commit in WB** (`:638`, gated by !stall_memwb); stores write dmem in MEM (`:568-575`, gated by !stall_exmem). CSR reads happen in EX with ad-hoc forwarding from MEM/WB (`:441-448`).
- Trap vs same-cycle CSR write: trap wins (`csr_file.sv:55-59`).
- Global freeze: `stall_idex/exmem/memwb = muldiv_busy`, and `stall_pc_ifid` includes muldiv_busy (`hazard_unit.sv:75-78`). The input is `muldiv_active = busy || start` (`core_top_pipelined.sv:393`), which also drives muldiv op-enable/isolation logic, so a PTW freeze must use a **new** freeze signal rather than reuse `muldiv_active`.

## c) IF stage
- Fetch is **registered/synchronous**: `if_instr_r <= imem[imem_off[16:2]]` with `pc` as address (`:63`), 1-cycle latency; `pc_d` carries the PC alongside (`:62`).
- **Two imem reads per cycle**: `pc` and `pc+4` (`:63-64`, lookahead word `if_instr_next_r`) feed the fusion detector. Translation must cover both; plan: translate `pc` only, mark lookahead invalid when `pc+4` crosses a 4 KiB page (ADR D2).
- imem and dmem are **separate arrays** (`:37, :42`), index bits [16:2] only, **no bounds check** (any address aliases modulo 128 KiB; MEM_BYTES=0x20000). Stores go to dmem only, so fetch never sees stores (no self-modifying code). Physical addresses outside the window alias silently — paging tests must keep PAs in range; no access-fault path exists.
- Existing `stall_pc_ifid` **holds IF/ID contents** (load-use semantics, bubble goes into ID/EX). An ITLB miss needs the opposite: hold PC but insert a **bubble into IF/ID** while ID/EX keep draining. New mechanism required.

## d) MEM stage / dmem port
- Address is the registered EX/MEM `mem_alu_result` (`:524`); dmem read is **unconditional every cycle**, registered into `mem_rdata_raw_d` (`:528-533`), data consumed in WB (`:611-619`). So a DTLB in MEM puts CAM+permission+PPN mux **in front of the BRAM address** in the same cycle.
- Store write enable/data are formed in MEM (`:546-575`); write enable must additionally be gated by translation success (adds the TLB path to the write-enable cone).
- Sub-word stores are implemented (byte/half lanes, `:552-565`) — **this contradicts the preamble's "full-word stores only"** gotcha; reconcile in HANDOFF.
- UART store at 0x80000000 is excluded from the mem write (`:526, :551`); the old "UART aliases mem[0..3]" bug is fixed per VERIFICATION_LOG (Stage 7 prep). A *load* from 0x80000000 still reads mem[0].
- PTW slot: the read port is always active, so a PTW read can use it only in cycles where MEM holds no load. Needs a read-address mux plus a "walker owns port" stall. Single port ⇒ no free slot without stalling.

## e) Fusion / pend2 vs faults and stalls (collision list)
1. **Wrong PC/instr for fused LW.** Idiom 5 (ADD/ADDI + zero-offset LW) is sent down ID/EX with `pc_in = id_pc` and `instr_in = id_instr` (the ADD's) (`:289, :295`; only idiom 3 changes pc). A load page fault on the fused LW would report mepc = ADD's PC. Correct mepc = ADD pc + 4.
2. **ADD result in flight.** The ADD result travels as pend2 (`:306-308, :245-261`, fires via `pend2_fire_valid`). It is architecturally older than the faulting LW and must commit; a flush that kills pend2 loses it.
3. **pend2 stall interplay.** `pend2_active` feeds `stall_pc_ifid` and `flush_ex` (`hazard_unit.sv:75,81`). Adding an ITLB-miss stall or a PTW freeze overlapping `pend2_active` is the same class as the earlier pend2 deadlock/extra-commit bugs.
4. **Lookahead across pages.** Idioms 1–5 consume `id_instr_next` (fetched from pc+4 with no translation/permission check). With paging, a pair spanning a page boundary could fuse an instruction from an unmapped or non-executable page.
5. Idiom 4 (SLT*+BEQ/BNE) and idiom 3 (AUIPC+JALR) have the same lookahead issue; idiom 3 also uses `pend2`.
6. A fault at MEM must override a same-cycle EX-stage redirect (branch/JAL/JALR/illegal), which has lower priority since it is younger.
Mitigation per D3: FUSION_EN=0 until B11c; lookahead-valid gating by same-page.

## f) SYSTEM decode; what sret / sfence.vma need
- Need new decode: ECALL, EBREAK, MRET, SRET, SFENCE.VMA (rs1/rs2 forms), WFI optional, and SYSTEM-with-funct3=000 must stop being "illegal".
- MRET/SRET: redirect to mepc/sepc plus privilege/mstatus update, serializing. SFENCE.VMA: flush TLBs per form at commit, flush pipeline behind it. satp write: commits in WB today, so it needs serialization (flush younger + stall until WB commit) before the next fetch.
- csr_file today is flat storage plus counters; S-mode needs a privilege register, mstatus/sstatus view, medeleg, scause/stval/sepc/stvec/sscratch/satp, trap-target selection by delegation.

## g) Effort estimates
| Item | Size | Reason |
|---|---|---|
| Privilege level + mstatus/sstatus fields, CSR file S-subset | Medium-Large | New state, field masking, S/M views; nothing exists |
| ecall/mret/sret decode + trap entry/return, medeleg delegation | Medium | New redirect sources, mstatus stack, cause set |
| Precise trap from MEM (kill EX younger, gate store, EX/MEM clear) | Medium-Large | EX/MEM clear is tied 0; store side effect in MEM; priority vs EX redirect |
| ITLB in IF with bubble-insert stall and lookahead same-page gating | Medium | New stall class; 2-read fetch |
| DTLB in MEM + new global freeze + PTW port mux | Large | Timing in front of BRAM address; freeze must not collide with muldiv/pend2 |
| satp/sfence serialization | Medium | CSR commits in WB |
| Fusion + MMU compatibility | Medium-Large | Items e.1–e.6 |
| Spike lockstep for S/U and paging | Medium | See Spike section; trace is sorted |

## Lockstep harness observations (affects the "0 divergences" claim)
- Spike invoked as `--isa=rv32im_zicsr_zicclsm -m0x80000000:0x1000000 --instructions=205 -l --log-commits` (`run_lockstep_pipeline.sh:39-41`): no S/U in ISA string, no `--priv`. Whether this Spike build accepts `--priv=msu` with this ISA string, and how it handles A/D (Svade vs hardware update), is **NOT RUN / unknown**.
- **Both traces are piped through `sort` before `diff`** (`:45, :47`), so the comparison is **order-insensitive** (multiset of commits). A paging-related misordering or wrong-PC trap entry could be masked. Recommend an ordered-compare mode before B11a.
- Fixed windows: 200 real instructions on Spike, 3000 RTL cycles (`:21-23`); tests that read CSRs/HPM are excluded from lockstep (`:20`).
- Spike memory is 16 MiB (`-m0x80000000:0x1000000`) vs RTL 128 KiB aliasing window: page tables/PAs beyond 128 KiB diverge by construction.
- Last recorded result in VERIFICATION_LOG: 92/92 lockstep + 7/7 standalone (not re-run here).
- Software: `link_spike.ld` places code at 0x80000000 (32K) and data at 0x80010000 (32K); crt0 installs `mtvec` only (`crt0.s`).
