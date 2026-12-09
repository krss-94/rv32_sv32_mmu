# Next prompt (paste with this zip)

B14 packaging is written (see HANDOFF.md FAST START). Remaining before v1.0-release: work through docs/release_checklist.md. Rules: real runs only, mark NOT RUN, no bg jobs (foreground <=285 s chunks).

1. On the VM: fresh clone, `make all`, `python3 scripts/print_scorecard.py`; push and get a CI run; put real badge in README.
2. Decide license (core MIT vs repo Apache-2.0); add SPDX headers; delete LICENSE.NOTE.
3. Record the demo (sw/mmu/demo, docs/demo_script.md) and link it in README.
4. Run close_limits/1..5 if time; update README limitations accordingly.
5. `git tag v1.0-release`.
