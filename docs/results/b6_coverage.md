# B6 coverage — what was measured, what is missing, and why

Reproduce: `make cov` (about 60 s). Tools: Verilator 5.020, pyvsc 1.1.0, Python 3.12.3.

## Stimulus
- 12 coverage runs x 12,000 translations: seeds 101-105 on arbiter mode 0 and mode 1, one ASID-thrash run (`dir_asid`) and one sfence-storm run (`dir_sfence`). Each run uses its own page-table root. The ASID pool toggles all 9 ASID bits.
- One directed D4/Svade run (`tb_mmu_d4_cov`, 14 checks) on top.
- Total 144,014 translations, 0 mismatches against the Python model. All 13 TB runs print PASS.
- pyvsc samples a monitor trace after the run (not live). The monitor and the TB are in `tb/cov/`.

## Functional coverage (pyvsc): 124 of 132 bins
| Group | Bins | Hit |
|---|---|---|
| CG_Walk | 12 | 12 |
| CG_Cause | 3 | 3 |
| CG_PermD | 32 | 32 |
| CG_PermI | 4 | 4 |
| CG_AD | 11 | 11 |
| CG_D4 | 2 | 2 |
| CG_TLB | 12 | 12 |
| CG_Fill | 24 | 16 |
| CG_Sfence | 24 | 24 |
| CG_Asid | 8 | 8 |

Unexplained holes: 0. Invariant counters (cause matches access type, no TLB entry with A=0, no store OK with D=0, no I-side D4, no bypass fault) are all 0.

### The 8 unhit bins: `CG_Fill` x `same_tag` (side x 4K/super x global)
These bins are unhit because the TB's page tables are consistent. They ARE reachable in the RTL: formal finds a same-tag fill at depth 14 when page-table contents are free (a global and a non-global entry for the same VA once satp.ASID flips back; a D4 invalidate kills one, the other completes the request, the request drops and the in-flight re-walk then fills a cached tag). The TLB handles it by overwriting in place and never keeps duplicate tags (`a_victim_same`, `a_no_dup`, proved unbounded for 2 entries). With the page-table-consistency assumption (`m_tables_consistent`: a fill never overlaps a different cached entry that could match the same lookup) `a_no_same_tag_fill` holds to BMC depth 30, so the hand argument made earlier ("cannot occur") is only valid under that software rule. Closing the bins in simulation needs a TB that changes tables without sfence; not done.

## Verilator coverage (RTL only, merged over all runs)
| Kind | Covered | % |
|---|---|---|
| line | 39 / 40 | 97.5 |
| branch | 80 / 82 | 97.6 |
| toggle | 1804 / 1868 | 96.6 |

Misses, all structural:
- Line `sv32_ptw.sv:114` (`default: state <= S_IDLE`) is unreachable in normal operation: `state_e` is 3 bits with 6 states, so encodings 6 and 7 are never entered (this is a defensive branch).
- Branch `sv32_ptw.sv:63` (`PA_W < 32`) and the `else` at line 85 (`PA_W < 34`): parameter branches. Coverage runs use the 32-bit PA configuration only, so PPN[21:20] and PA bits 33:32 never move.
- `mem_addr[1:0]`: word-aligned PTE addresses.
- `i_cause` bits 0-1 and `i_flt_cause_q` bits 0-1: the fetch cause constant is 12.
- `i_inv`, `i_adf`, `i_adf_hit`: I-side D4 never occurs (the invariant counter `i_side_d4` stays 0).
- `d_acc[1]`: the D side never issues the fetch encoding.

Parts not done: PyUVM, a live pyvsc sampler, and cocotb (cocotb needs a newer Verilator than 5.020).

## Property worth documenting: sfence starvation
With an sfence every 5-9 cycles no walk can finish, so the TB times out with 0 mismatches. That is starvation, not a wrong answer. It passes from 8 cycles up in this TB. A core that issues back-to-back sfences can starve translations.
