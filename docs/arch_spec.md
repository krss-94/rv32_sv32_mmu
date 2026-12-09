# rv32_sv32_mmu — Architecture Spec v1.0

## 1. Scope (frozen)
Sv32 only; M/S/U; 4 KiB pages + 4 MiB superpages; split fully-associative I/D TLBs; one shared 2-level hardware walker; ASID (9 bit) + global; `sfence.vma` (4 forms); Svade; faults 12/13/15; `PA_W` parameter (default 32).
Out of scope: Sv39/48, H-ext, PMP, hardware A/D update, A-extension, interrupt delegation, multi-core, misaligned cross-page accesses.

## 2. Bit layouts
VA = `{VPN1[31:22], VPN0[21:12], offset[11:0]}`.
PTE = `{PPN1[31:20], PPN0[19:10], RSW[9:8], D[7], A[6], G[5], U[4], X[3], W[2], R[1], V[0]}`.
satp = `{MODE[31], ASID[30:22], PPN[21:0]}`; MODE=0 bare, MODE=1 Sv32.

## 3. Translation algorithm
Applies when effective privilege is U or S and satp.MODE=1. Effective privilege for loads/stores is MPP when current priv is M and mstatus.MPRV=1; fetches never use MPRV. Otherwise (M effective, or MODE=0) VA==PA.
1. a = satp.PPN*4096, i = 1.
2. pte = mem[a + VPN[i]*4]. If V=0 → fault. If W=1 and R=0 → fault (reserved).
3. If R=1 or X=1: leaf. Else pointer: if i=0 → fault; else a = pte.PPN*4096, i = 0, goto 2.
4. Leaf at i=1 with PPN0≠0 → fault (misaligned superpage).
5. Permission check (§5). Fail → fault.
6. PA = leaf PPN (superpage: PPN1 ‖ VPN0) ‖ offset, truncated to `PA_W` bits. With PA_W=32 PPN[21:20] are ignored.
Max 2 PTE reads per walk. Fault cause = 12 fetch / 13 load / 15 store; `xtval` = faulting VA.

## 4. Fault classification (model `reason` strings)
invalid-L1, invalid-L0, reserved-W-no-R, misaligned-super, nonleaf-at-L0, plus permission reasons in §5.

## 5. Permission rules (leaf PTE, effective priv U or S)
- U effective: page must have U=1.
- S effective on U=1 page: fetch always faults; load/store need SUM=1.
- Fetch needs X. Load needs R, or X with MXR=1. Store needs W.
- Svade: A=0 faults on any access; D=0 faults on store.
- `ad_only_fail` (perm block output): access would be permitted if A=1 and (for store) D=1, but fails only because of A/D.

## 6. Svade + D4
Hardware never updates A/D. Rule D4: an A/D-only failure on a TLB hit invalidates that entry (invalidate-by-index) and re-walks; the walk's result decides fault vs success. Rationale: a load-filled entry can hold D=0; after software sets D=1 and returns, a store must not keep faulting on the stale entry. Re-walking at any time is architecturally legal. Faulting walks never fill the TLB.

## 7. sfence.vma (rs1 = VA reg, rs2 = ASID reg)
| rs1 | rs2 | Flushes |
|---|---|---|
| x0 | x0 | all entries |
| ≠x0 | x0 | all entries (global or not) whose VA matches (superpage: VPN1 match) |
| x0 | ≠x0 | non-global entries with ASID = rs2[8:0] |
| ≠x0 | ≠x0 | non-global entries with ASID = rs2[8:0] and VA match |
This implementation is exact for the four forms (no over-flush). Over-flushing globals when rs2≠x0 would also be legal but is not done. If `sf_v` and `fill_v` occur in the same cycle, the sfence wins and the fill is dropped.

## 8. PA_W
Parameter `PA_W` (default 32, ≤34). Walker addresses and returned PAs are truncated to `PA_W`; PPN bits above are ignored, documented as a limitation.

## 9. Module interfaces (v1.0)
**sv32_perm** (comb): in `pte_flags[7:0]` (D A G U X W R V), `acc[1:0]` (0 load, 1 store, 2 fetch), `eff_s` (1=S, 0=U), `sum`, `mxr`; out `ok`, `ad_only_fail`.
**sv32_tlb** (`ENTRIES`≥2): lookup `lk_vpn[19:0]`, `lk_asid[8:0]` → `hit`, `hit_idx`, `hit_ppn[21:0]`, `hit_super`, `hit_flags[7:0]`; fill `fill_v`, `fill_vpn`, `fill_asid`, `fill_ppn`, `fill_super`, `fill_flags` (same-tag entry overwritten, else round-robin victim); `inv_v`, `inv_idx`; sfence `sf_v`, `sf_va_v`, `sf_vpn`, `sf_asid_v`, `sf_asid`. Hit: valid & (global | ASID match) & (superpage ? VPN1 match : VPN match). Output PPN for a superpage merges `hit_ppn[21:10]` with `lk_vpn[9:0]`.
**sv32_ptw**: req `req_valid/req_ready`, `req_va`, `req_acc`, `req_eff_s`, `sum`, `mxr`, `satp`; memory `mem_rd`, `mem_addr`, `mem_rvalid`, `mem_rdata` (response ≥1 cycle after request); response `resp_valid`, `resp_fault`, `resp_cause`, `resp_ppn`, `resp_super`, `resp_flags`, `resp_vpn`.
Timing (TLB hit, combinational lookup within the requesting stage):
```
cycle:    0     1
lk_vpn  [ A ]
hit       1  → ppn valid same cycle (D1/D2 decide the stage)
```
Miss: requester stalls; `req_valid` → walk (2–5 cycles + memory latency) → `resp_valid` → fill → retry hits.

## 10. Parameters
`ENTRIES`, `PA_W`, `I_ENTRIES`, `D_ENTRIES`, `ARB_MODE` (0 D-priority, 1 round-robin).

## 11. Amendments after implementation (B3/B4)
- TLB victim policy: first invalid entry, else round-robin; same-tag fill overwrites in place. `ENTRIES` must be a power of two.
- Update-port priority: sfence > invalidate-by-index > fill (a fill in the same cycle as sfence/inv is dropped).
- Lookup multi-hit (only possible with stale/inconsistent entries): lowest index wins.
- PTW takes `req_satp_ppn` (caller handles satp.MODE and effective privilege), runs `sv32_perm` on the leaf, and reports structural and permission faults identically (cause by access type). A faulting walk never fills the TLB.
- Memory protocol: `mem_rd` pulse, response >= 1 cycle later.

## 12. B9a: fetch-side integration and walker arbitration (verified in B9b session)
- IF requests `pc` every cycle. Paging applies when `satp.MODE=1` and `priv != M`; effective privilege for fetch is the real privilege (MPRV never applies). Otherwise `i_done=1` with PA=VA, i.e. the old untranslated path.
- Hit: PA used in the same cycle. Miss: `pc` holds, NOPs enter IF/ID, the walker runs (stall IF only). Fault: NOP tagged `fault` enters the pipe; the trap (cause 12, tval = fetch VA, epc = fetch VA) is taken in EX; delegation via medeleg bit 12 as for other causes.
- Walker memory port: page tables are read from dmem on a dedicated read port. `mem_rvalid` follows `mem_rd` by one cycle. If MEM commits a store to the same word in the cycle of the walker read, the stored bytes are merged into the word the walker sees. The walker never stalls MEM and MEM never stalls the walker. The D-side is not translated in B9a, so there is no I-vs-D walker contention yet; the arbiter (ARB_MODE 0, D priority) is unchanged.
- Redirect during an outstanding request: the request is orphaned and completed (D7). satp ASID/PPN are frozen while a walk is outstanding.
- satp write and sfence.vma commit in EX and redirect to pc+4.
- Debug (not architectural): `dbg_itlb_hit_cnt`, `dbg_itlb_miss_cnt`, `dbg_ptw_rd_cnt`; `-DB9A_TAP` adds a windowed per-cycle tap (`+tap_lo=`, `+tap_hi=`) on stderr.

## 13. B9b: data-side integration (DTLB in MEM)
- Lookup point (D1): the D-port is driven from the registered EX/MEM address `mem_alu_result`. `d_req_valid` = MEM holds a load/store; translation is on when `satp.MODE=1` and the effective privilege is not M. Effective privilege = `mstatus.MPRV ? mstatus.MPP : priv`; `d_eff_s` = (effective privilege == S); SUM/MXR come from mstatus. The dmem address, the store write-enable and the UART compare use the translated PA; the committed-store trace (`dbg_mem_addr`) keeps the VA (Spike logs VAs).
- Hit: PA used the same cycle, no stall. Miss (`d_wait`): the **whole pipe freezes** through the same path as `muldiv_busy` (`hazard_unit.muldiv_busy` input = `muldiv_active || d_wait`). The EX instruction is held: while `d_wait`, EX may not redirect, be flushed, write a CSR, issue sfence or start a muldiv. Because the pipe is frozen the request is stable, so the D side needs no orphan state (contrast D7 for the fetch side), and satp/priv/mstatus cannot change under a walk.
- Fault (`mem_flt_now`, cause 13 load / 15 store, tval = VA, epc = the MEM instruction's PC): taken in the cycle the MMU reports done+fault (not while a muldiv freeze is running; it waits for muldiv done). Priority over everything in EX that cycle: EX redirect, EX trap, mret/sret, CSR write, sfence, muldiv start and the EX->MEM transfer are all suppressed; the faulting instruction becomes a bubble into WB (no load writeback) and its store is gated (no memory write, no trace line). Delegation uses the real privilege and `medeleg[cause]`.
- D4 and permission failures on hits are decided inside `sv32_mmu_top` (A/D-only failure invalidates and re-walks; other failures fault immediately).
- Arbitration with the I-port: D-priority (`ARB_MODE=0`). The walker is serialized, so a D miss waits at most for the I walk already in flight (<= ~18 cycles, B7 a_progress), and an I miss waits for at most the D walk in flight plus any D walk granted ahead of it. The thrash tests terminate with max stall runs of 6 (I) and 10 (D) cycles.
- Debug (not architectural): `dbg_dtlb_hit_cnt` (MEM op translated on its first MEM cycle), `dbg_dtlb_miss_cnt` (ops that needed a walk); `-DB9A_TAP` also prints a `DTAP` line per cycle.
- Found while testing: see D8 (latent B9a fetch-fault latch bug fixed in this block).

## 14. B9c: satp write, sfence.vma and stale-walk safety
- **Context change** (satp write, sfence.vma): younger instructions are flushed and refetched (`ex_flush_next`, pc+4). Walks in flight are discarded: sfence via `sf_v`, satp write via `walk_kill` (D9). `walk_kill` invalidates no TLB entry; entries are ASID-tagged and a satp write with a different ASID needs no flush.
- **No satp freeze**: the MMU always sees live satp. A fill is only possible if no sfence/satp write occurred between walker grant and response.
- **Generation check**: `gen` (8 bit) increments on sfence/walk_kill, is sampled at grant, compared at every fill. Mismatch -> `B9C_ASSERT` message and `dbg_stale_fill_cnt++` (never expected).
- **Stores vs later translations**: in-order pipe; a store in MEM writes before an sfence/satp write in EX retires, and the walker is held off in cycles where MEM commits a store; no extra stall.
- **Stale without sfence**: changing a PTE or the root under an unchanged ASID without sfence.vma leaves cached translations in use (architecturally allowed). The core keeps them until sfence/eviction. Spike flushes more, so such tests are self-checked.
- **Traps/mret do not kill walks**: they do not change satp; an orphaned walk's valid fill is kept.

## Pointer PTE reserved bits (Finding 1)
A non-leaf (pointer) PTE at level 1 with U, A or D set is treated as reserved: the walker raises a page fault instead of descending to level 0. This matches Spike. Check the exact privileged-spec wording before citing a spec version.
