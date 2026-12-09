# B12 TLB open items, addendum: all mutations of $procmux$1001 and $procmux$760

Old mutant ids 24 and 76 could not be mapped: mcy ids change between `mcy init` runs and the old db.sqlite3 was not available. All 142 yosys mutations of the two cells were checked instead (26 on $procmux$1001 = same_idx mux, 116 on $procmux$760 = entry 3 flags hold-mux on inv_v). RTL: B11c progress9 (cells identical to the earlier design.il).

Method (ind1.sh): both designs share the same arbitrary flop state (`expose -evert-dff t:$adff t:$dff`), same inputs; miter compares ports + next state; `sat -prove trigger 0`. Pass = unbounded equivalence (reset values identical, no mutation touches reset). Fail = differs from SOME state, reachability NOT checked.

## Proven equivalent (7, all on $procmux$1001)
| row | mutation |
|---|---|
| 120 | -mode cnot0 -cell $procmux$1001 -port Y -portbit 0 -ctrlbit 1 |
| 124 | -mode const1 -cell $procmux$1001 -port Y -portbit 1 |
| 130 | -mode const0 -cell $procmux$1001 -port B -portbit 0 |
| 134 | -mode const1 -cell $procmux$1001 -port B -portbit 1 |
| 137 | -mode const1 -cell $procmux$1001 -port A -portbit 0 |
| 141 | -mode const1 -cell $procmux$1001 -port A -portbit 1 |
| 142 | -mode cnot0 -cell $procmux$1001 -port A -portbit 1 -ctrlbit 0 |

Reason: same_idx only reaches victim when have_same; a later loop iteration always overrides the forced bit.

## Step-check FAIL: 135 mutations (unclassified)
Real difference or unreachable state not determined. Includes ALL 116 mutations of $procmux$760, so mutant 76 is NOT closed.

Hypothesis (untested): 76 forces e_flags[3][0] (PTE V bit) on the hold path; differs only if a fill carries V=0, which the MMU never issues. Test: fill flags[0]=0, invalidate another index, look up entry 3, check hit_flags[0].

## Invalid earlier result
A first bounded from-reset sweep used `miter -make_outputs`, which also compares the internal same_idx wire; its 63 'DIFF' rows for $procmux$760 are artifacts. Ignore.

## Not done
Not run against tb_tlb / replay benches; no directed test written yet; scripts hardcode /tmp paths.

## Update: directed bench `tb/tlb/tb_tlb_open.sv` (standalone, tb_tlb.sv untouched; NO RTL changes)
- Clean RTL: PASS, 107 checks (`verif/mcy/tlb/open2/run_tb_open.sh`, row 0).
- Stimulus: (A) per-slot flag fidelity with 3 flag patterns (V=0 pattern, its complement with G cleared, V=0 pattern with G=1), so every flag bit is seen as 0 and as 1; (B) invalidate-by-index of slot j keeps the flags of every other slot; (C) same-tag refill lands in the same slot for all 4 slots, no duplicate; (D) same-tag refill in a full TLB does not advance rr_ptr.
- NOTE: fills V=0 on purpose. The MMU never fills V=0, so these mutants stay system-level equivalent (see 76 analysis); the bench closes the isolated-TLB gap.
- Mutant 76 as reconstructed (row 3: $procmux$760 Y bit0 const1, forces e_flags[3][0]=1): KILLED. From-reset port-only miter: differs at TLB level within 5 cycles (fill with V=0); with fill_flags[0] pinned to 1 it is equivalent to depth 5 (bounded, not a proof).
- All 16 const0/const1 mutations of $procmux$760 Y bits 0-7: first bench version (single V=0 pattern) killed 8 and missed 8 whose forced value equals the pattern bit; 3-pattern version kills all 8 checked survivors (rows 2,8,13,17,22,27,33,38) and row 3 etc. Raw first-version table: kill760_firstversion.txt (superseded).
- $procmux$1001 (same_idx mux): 7 proven equivalent (1-step induction); the other 19 (rows 117,118,119,121,122,123,125,126,127,128,129,131,132,133,135,136,138,139,140) are ALL killed by tb_tlb_open.
- So for both cells: every mutation is either proven equivalent (7), or killed by tb_tlb_open (19 on $procmux$1001 + the 9 $procmux$760 const rows tested).
- Still not run through this bench: the other $procmux$760 modes (inv, cnot0, cnot1, S/A/B ports) and the rest of the 142 not listed above. Their status stays 'step-check FAIL, unclassified' until run.
- Mutant 24 (same_idx bit forced 1): if it is one of the 7 equivalent rows it is closed by proof; if it is one of the 19 it is closed by kill. Either way no survivor on this cell remains among the mutations I enumerated. Caveat: old ids could not be mapped, so this is by cell, not by id.
