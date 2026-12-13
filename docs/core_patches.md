# Rebuilding the patched core

Run from the root of a copy of `krss-94/riscv-fusion-isolation-pipeline` at `30fa157`.
`REPO` is your clone of this repository.

```bash
for p in b8b/b8b_core b9a/b9a_over_b8b b9b/b9b_over_b9a b9c/b9c_over_b9b \
         b11c/b11c_fusion_pend2_pc; do
  patch -p1 < "$REPO/rtl/core_patches/$p.patch" || break
done
```

The Finding 1 fix (`rtl/core_patches/b11b/`) is already in `rtl/mmu` and `model/`.

BRAM variant: then apply `rtl/core_patches/bram/bram_inference.diff`.
