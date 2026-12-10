Independent run in a cloud sandbox (Verilator 5.020, Spike 8d3aef6, riscv64-unknown-elf-gcc 13.2.0), 2026-12-10. Configs A (0 0 0), B (1 0 0), D (1 1 0), X (1 1 1) on the BRAM-patched core.
Logs hold the same 50 + 2 PASS lines as the user's own VM config A run (docs/results/bram/bram_directed_A.log); line order differs because run_all.sh sorts by locale.
simbin md5s (sandbox build, not comparable to the VM): A a4577c331eb883adf5f4f097762584c2, B 169d3292e9858e65a10c1269c3c9ae3a, D a3063842d1dfc2e83c4f08d2ad199322, X f764d24910614ab886e0f9a11c7c79f2.
Build-time warning counts per config (from the sandbox build output): B 2, D 3, X 4.
