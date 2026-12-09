# B12 open items: 8 undetected PTW mutants + 6 TLB survivors
Everything below was run in the sandbox (Yosys 0.33, Verilator 5.x). Bounded results are marked; none is a full proof unless stated.

## PTW (ids 2, 9, 14, 23, 54, 128, 134, 148)
Method: yosys miter of mutant vs original, protocol-constrained (response exactly 1 cycle after mem_rd; req_acc=3 mapped to 0 because 3 is not a legal access), compare handshake always and payload only when observable (mem_addr when mem_rd; resp payload when resp_valid, flags/ppn/super only when !fault). Depth 40 from reset. Control (unmutated vs itself) = EQUIV.
| id | observable-miter | mmu-level result | class |
|---|---|---|---|
| 9  | EQUIV<=40 | - | equivalent for legal inputs (diff only at acc=3) |
| 14 | EQUIV<=40 | - | equivalent (mem_addr differs only when mem_rd=0) |
| 23 | EQUIV<=40 | - | equivalent (same) |
| 134 | EQUIV<=40 | - | bounded-equivalent, not proven |
| 2  | DIFF (D bit forced 1 in non-fault flags) | KILLED by tb_mmu_d4 (3 errors) and mmu_top seed 2 | real bug; MCY ptw bench is blind to resp_flags, mmu sims catch it |
| 54 | DIFF (G inverted) | KILLED only by new tb_mmu_flags | real test gap, now closed |
| 128 | DIFF (G flipped for X pages) | KILLED only by new tb_mmu_flags | real test gap (wrong-ASID hit), now closed |
| 148 | DIFF (R forced 1) | passes d4, mmu_top, formal dp30; KILLED by tb_mmu_flags on an RTL-level equivalent (`resp_flags = r_flags | 8'h02`) | real test gap, now closed. Caveat: the yosys-netlist form (`assign r_flags[1]=1`) is multi-driven in Verilator and not faithfully simulated, so its sim result is meaningless |
New test: `tb/mmu/tb_mmu_flags.sv` (9 checks): PASS on clean RTL; added as step 7 of `scripts/run_sim.sh` (not re-run through the full script).
Formal mmu_top dp30 (BMC 30) did NOT kill 2, 54, 128 or 148: the formal properties don't cover flag fidelity.
Caveat: 54 and 128 were killed on the netlist form; the netlist and RTL forms were not both checked for them.

## TLB (ids 16, 24, 76, 115, 139, 163)
Method: yosys equiv_make + equiv_induct (flops paired by name, unbounded induction). Sanity: control proven; killed mutants 2 and 3 correctly NOT proven.
- 16: EQUIV-PROVEN. 115: EQUIV-PROVEN. Equivalent mutants.
- 24, 76, 139, 163: NOT proven (induction without reachability strengthening can fail on unreachable states). All four survived 207 random seeds x 12000 ops. A from-reset abc BMC/PDR check timed out even on the control, so no reachable-state result. Status: UNRESOLVED, not proven equivalent, no directed test written.

### TLB survivors at system level (added)
Mutated TLB netlists plugged into the full MMU and run against tb_mmu_d4, tb_mmu_flags and tb_mmu_top (3 configs, 4 runs; script `verif/mcy/tlb/open6/tlb_top_sim.sh`): 24, 76, 139, 163 all PASS everything (control also PASS). So they survive at the MMU level too, not only in the TLB-level benches.
Reasoning (analysis, not proof):
- 139: V bit (flags[0]) forced to 1 on hit_flags. Valid entries always have V=1 (fills come only from valid PTEs) and hit_flags is ignored on a miss, so it is behaviourally equivalent in the system; not equivalent for the isolated TLB module with arbitrary fill flags.
- 163: one entry's `e_v` term forced to 1 inside same_tag. A stale invalid entry can then be chosen as the fill target; this changes replacement placement/eviction order, not translation results. Expected visible only as walk counts.
- 24 (same_idx bit forced 1) and 76 (inv path bit 0 forced 1): not explained; which unrolled iteration the cell belongs to was not identified. Still UNRESOLVED.
Status: 16, 115 proven equivalent; 139, 163 explained as system-level-equivalent; 24, 76 unresolved.
