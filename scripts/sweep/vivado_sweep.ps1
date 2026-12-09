# B13b: standalone MMU synth+impl for the 12 sweep points at one common period (8.0 ns). ~3 min each on the Windows VM (~35 min total).
# Run from C:\work\rv32_sv32_mmu. Skips points already done at this period (look for tag s_<I>x<D>). Then copy fpga\runs back and run parse_vivado.py.
Set-Location C:\work\rv32_sv32_mmu
foreach ($i in 2,4,8) { foreach ($d in 2,4,8,16) {
  $tag = "s_${i}x${d}"
  if (Get-ChildItem fpga\runs -Directory -ErrorAction SilentlyContinue | Where-Object { (Test-Path "$($_.FullName)\summary.txt") -and ((Get-Content "$($_.FullName)\summary.txt") -match "tag=$tag ") }) { Write-Host "skip $tag"; continue }
  vivado -mode batch -source fpga/tcl/build_batch.tcl -tclargs mmu 8.0 $tag $i $d 0 | Select-String "summary|stage=mmu|ERROR"
}}
Get-ChildItem fpga\runs -Directory | ForEach-Object { "$($_.Name): " + (Get-Content "$($_.FullName)\summary.txt") }
