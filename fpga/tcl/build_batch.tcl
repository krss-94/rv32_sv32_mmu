# B13a Vivado batch flow.  STATUS: NOT RUN (written without Vivado access).
# Usage (from repo root, Vivado Tcl shell / cmd):
#   vivado -mode batch -source fpga/tcl/build_batch.tcl -tclargs <stage> <period_ns> <tag> [ie] [de] [arb]
#     stage  : mmu  = OOC synth+impl of sv32_mmu_top alone (generics ie/de/arb)
#              core = core_top_synth_wrapper (core + MMU, I/D=4 ARB=0 hardcoded in core RTL), FUSION/ISOL/BR below
#     period : target clock period in ns (first guess: mmu 10.0, core 18.0 -- core repo closed 18 ns, 14 ns marginal)
#     tag    : free label, used in run dir name
# Env overrides: PART (default xc7a100tcsg324-1, taken from core repo RESULTS.md -- CONFIRM), F I B (core cfg, default 1 0 0), MEMHEX (default 4000)
set stage  [lindex $argv 0]
set period [lindex $argv 1]
set tag    [lindex $argv 2]
set ie  [expr {[llength $argv] > 3 ? [lindex $argv 3] : 4}]
set de  [expr {[llength $argv] > 4 ? [lindex $argv 4] : 4}]
set arb [expr {[llength $argv] > 5 ? [lindex $argv 5] : 0}]
proc env_or {n d} { if {[info exists ::env($n)]} {return $::env($n)} else {return $d} }
set part [env_or PART xc7a100tcsg324-1]
set F [env_or F 1]; set I [env_or I 0]; set B [env_or B 0]; set MEMHEX [env_or MEMHEX 4000]

set root [file normalize [pwd]]
set date [clock format [clock seconds] -format %Y%m%d]
set n 1
while {[file exists $root/fpga/runs/run_${date}_v$n]} {incr n}
set rd $root/fpga/runs/run_${date}_v$n
file mkdir $rd
set_param general.maxThreads 2

set mmu_files [list $root/rtl/pkg/sv32_pkg.sv $root/rtl/mmu/sv32_perm.sv $root/rtl/mmu/sv32_tlb.sv \
                    $root/rtl/mmu/sv32_ptw.sv $root/rtl/mmu/sv32_ptw_arb.sv $root/rtl/mmu/sv32_mmu_top.sv]
if {$stage eq "mmu"} {
  set top sv32_mmu_top
  read_verilog -sv $mmu_files
  set generics "-generic I_ENTRIES=$ie -generic D_ENTRIES=$de -generic ARB_MODE=$arb"
} elseif {$stage eq "core"} {
  # CORE_DIR = patched core checkout (core @30fa157 + b8b,b9a,b9b,b9c,b11c patches); default ../core_b11c
  set cdir [file normalize [env_or CORE_DIR $root/../core_b11c]]
  set top core_top_synth_wrapper
  set f [open $root/fpga/src/core_top_synth_wrapper_sv.tmpl r]; set t [read $f]; close $f
  set t [string map [list @MEMHEX@ $MEMHEX @F@ $F @I@ $I @B@ $B] $t]
  set f [open $rd/core_top_synth_wrapper.sv w]; puts $f $t; close $f
  file copy -force $root/fpga/src/imem_init.hex $rd/imem_init.hex
  set core_files {}
  foreach m {alu csr_file decoder hazard_unit imm_gen isol_gate muldiv muldiv_iter pipeline_regs regfile_pipelined trap_unit core_top_pipelined} {
    lappend core_files $cdir/rtl/$m.sv }
  read_verilog -sv $mmu_files
  read_verilog -sv $core_files
  read_verilog -sv $rd/core_top_synth_wrapper.sv
  set generics ""
} else { error "stage must be mmu|core" }

# period override applied after synth_design below

cd $rd
set t0 [clock seconds]
set xf [open $rd/clk.xdc w]; puts $xf "create_clock -name clk -period $period \[get_ports clk\]"; close $xf
read_xdc -mode out_of_context $rd/clk.xdc
eval synth_design -top $top -part $part -mode out_of_context -flatten_hierarchy rebuilt $generics
write_checkpoint -force post_synth.dcp
report_utilization    -file util_synth.rpt
report_timing_summary -file timing_synth.rpt
if {[info exists ::env(EXPLORE)] && $::env(EXPLORE) == 1} {
    opt_design -directive Explore
    place_design -directive ExtraTimingOpt
    phys_opt_design -directive AggressiveExplore
    route_design -directive Explore
    phys_opt_design -directive AggressiveExplore
} else {
    opt_design
if {[info exists ::env(PLACE_DIR)] && $::env(PLACE_DIR) ne ""} { place_design -directive $::env(PLACE_DIR) } else { place_design }
phys_opt_design; route_design
}
write_checkpoint -force post_route.dcp
report_utilization    -file util.rpt
report_utilization -hierarchical -file util_hier.rpt
report_timing_summary -delay_type min_max -max_paths 10 -file timing.rpt
report_timing -max_paths 5 -nworst 1 -path_type full -file crit_paths.rpt
report_power -file power.rpt
report_drc   -file drc.rpt
# one-line summary
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
set f [open summary.txt w]
puts $f "stage=$stage tag=$tag part=$part period=$period wns=$wns whs=$whs cfg(F,I,B)=$F$I$B ie/de/arb=$ie/$de/$arb elapsed_s=[expr {[clock seconds]-$t0}] vivado=[version -short]"
close $f
puts [read [open summary.txt r]]


