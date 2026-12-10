# PROGRESS (checkpoint)

Status: **COMPLETE** (2026-12-09)

- Completed modules: all 8 `_opt` RTL files in rtl/ (compile together with Icarus 12).
- Pending modules: none.
- Completed tests: 8 original TBs on baseline and `_opt` (all pass); tb_new_core_random on both (pass,
  with all 3 new-path coverage points hit); baseline vs optimized performance captured in REVIEW.md.
- Integrity: 78 original files re-verified unchanged (results/baseline_hashes.sha256).
- Unresolved issues: ALU SLT signedness and shift-amount width are open spec questions (REVIEW #9, #10);
  synthesis area/timing not measured (no tool).
- Next action: none required. Optional: synthesize both cores (e.g. Yosys/Quartus) to measure area/timing,
  and decide SLT/shift semantics.
