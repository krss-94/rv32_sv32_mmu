# LIMITS: (a) Vivado numbers are one run each -> measure the run-to-run noise by perturbing the target period; (b) core Fmax with fusion OFF measured only at 14 ns.
# Windows VM, from C:\work\rv32_sv32_mmu.  Run: powershell -ExecutionPolicy Bypass -File 4_vivado_more.ps1   (~8 mmu runs x ~3 min + 3 core runs x ~7 min = ~45 min)
Set-Location C:\work\rv32_sv32_mmu
# (a) noise probe: four contested points at 7.5 and 8.5 ns (8.0 ns already exists)
foreach ($p in @(@(4,4),@(8,4),@(4,8),@(8,8))) { foreach ($per in 7.5,8.5) {
  $tag = "n_$($p[0])x$($p[1])_$per"
  vivado -mode batch -source fpga/tcl/build_batch.tcl -tclargs mmu $per $tag $p[0] $p[1] 0 | Select-String "stage=mmu|ERROR"
}}
# (b) core, fusion off, other periods
$env:F=0; $env:I=0; $env:B=0; $env:CORE_DIR="C:\work\core_b11c"
foreach ($per in 12.0,13.0,15.0) { vivado -mode batch -source fpga/tcl/build_batch.tcl -tclargs core $per "core_F0_$per" | Select-String "stage=core|ERROR" }
Get-ChildItem fpga\runs -Directory | ForEach-Object { "$($_.Name): " + (Get-Content "$($_.FullName)\summary.txt") } | Select-String "tag=n_|tag=core_F0_"
