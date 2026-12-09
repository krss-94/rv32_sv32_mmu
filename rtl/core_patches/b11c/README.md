Apply from the core root AFTER b8b,b9a,b9b,b9c: `patch -p1 < b11c_fusion_pend2_pc.patch` (core_top_pipelined.sv only; dry-run verified).
Fixes: (1) pend2 write overwrote the primary write when rd equal (call = auipc ra + jalr ra hung); (2) idiom-5 fault reported ADD/ADDI pc instead of LW pc.
Evidence: docs/results/b11c_results.md. Re-run the core's own 92/92 lockstep before merging (fused-LW commit pc changed).
