# rv32_sv32_mmu — targets implemented through B4. Needs: verilator>=5, sby+z3, python3, pytest.
RTL := rtl/pkg/sv32_pkg.sv rtl/mmu/sv32_perm.sv rtl/mmu/sv32_tlb.sv rtl/mmu/sv32_ptw.sv rtl/mmu/sv32_ptw_arb.sv rtl/mmu/sv32_mmu_top.sv
W   := build
.PHONY: randlock randcheck sw smoke props mutants all lint pytest sim sva formal covers lockstep cov mutate_quick clean smoke toolcheck versions flatten
all: lint pytest sim sva formal
lint:
	verilator --lint-only -Wall rtl/pkg/sv32_pkg.sv rtl/mmu/sv32_perm.sv --top-module sv32_perm
	verilator --lint-only -Wall rtl/mmu/sv32_tlb.sv --top-module sv32_tlb -GENTRIES=4
	verilator --lint-only -Wall rtl/pkg/sv32_pkg.sv rtl/mmu/sv32_perm.sv rtl/mmu/sv32_ptw.sv --top-module sv32_ptw
	verilator --lint-only -Wall $(RTL) --top-module sv32_mmu_top
pytest:
	python3 -m pytest -q tests_py
sim:
	bash scripts/run_sim.sh
sva:
	bash scripts/run_sva.sh
flatten:
	python3 scripts/flatten_pkg.py rtl/pkg/sv32_pkg.sv formal/gen rtl/mmu/sv32_perm.sv rtl/mmu/sv32_ptw.sv rtl/mmu/sv32_mmu_top.sv
formal: flatten
	cd formal && ./run_covers.sh
	cd formal && sby -f perm.sby bmc && sby -f perm.sby prove && sby -f perm.sby cover
	cd formal && REQUIRE_PDR=1 ./run_abc.sh arb.sby dp_bmc 16 && REQUIRE_PDR=1 ./run_abc.sh arb.sby rr_bmc 16 && REQUIRE_PDR=1 ./run_abc.sh ptw.sby bmc 24
	cd formal && ./run_abc.sh tlb.sby g0_bmc 20 && ./run_abc.sh tlb.sby g1_bmc 20 && ./run_abc.sh tlb.sby inv_bmc 20
	cd formal && ./run_abc.sh tlb_struct.sby n2 16 && ./run_abc.sh tlb_struct.sby n4 16
	cd formal && ./run_int.sh tlb_struct.sby n2 60 && ./run_int.sh tlb.sby inv_bmc 150
	cd formal && ./run_abc.sh mmu_top.sby dp 30 && ./run_abc.sh mmu_top.sby rr 30
props: flatten            # each top-level property alone (names the failing one); CONTRACT=0 drops the page-table-consistency assumption
	cd formal && BMC_TIMEOUT=250 ./run_props.sh 20 dp
mutants:
	bash verif/mutation/formal_mutants.sh 12 && bash verif/mutation/formal_mutants_ptw.sh && bash verif/mutation/formal_mutants_top.sh 24
# B11a: per-commit lockstep vs Spike. env: CORE (patched b8b..b9c, never built), SPIKE, CC/OBJCOPY/OBJDUMP; optional CONFIGS, WORK, JSON
lockstep:     ; bash tb/lockstep/run_lockstep_mmu.sh
# B11b: random-program lockstep (env as lockstep + SEEDS, N, FINDING1). randcheck = host-only self-tests of the generator, checker and fault handler
randlock:     ; bash tb/lockstep/run_rand_mmu.sh
randcheck:    ; python3 tests_py/test_rand_prog.py && bash tests_py/host_rp/run.sh && python3 tb/lockstep/rand_prog.py check --seeds 101 102 103 104 105 --n 1000
cov:          ; bash scripts/run_cov.sh
mutate_quick: ; @echo "TODO (B12)"
clean:        ; rm -rf $(W) formal/perm_bmc formal/perm_prove formal/perm_cover
toolcheck:    ; bash scripts/smoke_test.sh
versions:     ; bash scripts/collect_versions.sh

# B10a: bare-metal tests. sw builds them; smoke needs CORE (core copy with harness/), SPIKE, SIM (FUSION_EN=0 sim) and CC/OBJCOPY/OBJDUMP if not riscv32-*.
sw:
	$(MAKE) -C sw/mmu
smoke: sw
	cd sw/mmu && bash run_smoke.sh
