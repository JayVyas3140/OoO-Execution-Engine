# PROGRESS (final_v2) - state: COMPLETE except items marked BLOCKED/UNVERIFIED

## Completed
- Phase 1 baseline: folder baseline identified (sha256 lists); external ZIP **BLOCKED** (not in sandbox); `scripts/compare_baseline.py` provided; v1 claims reproduced.
- Phase 2: `scripts/run_regression.sh` (+ `.ps1` UNVERIFIED), negative-tested; `mutation_check.sh` 10/10 killed.
- Phase 3: register init (written vector + init port), oldest-first RS (age matrix), reset gating, ALU semantics kept/tested, reset tests, simultaneous-event coverage.
- Phase 4: 31 tests PASS on base/v1/v2/v2age0; 10 random seeds × 1000 instr; deterministic across runs.
- Phase 5 formal: ROB/RAT/RS/EU/RF PROVEN by induction; ALU equivalence PROVEN; core BOUNDED depth 12.
- Phase 6-7: Yosys+sky130 synthesis of base(obs)/v1/v2/v2age0, ABC-based pre-layout timing (not OpenSTA).
- Phase 9: benchmark tables; Phase 10: README with Icarus/ModelSim/Windows/Yosys commands.
- Export: `OoO_Final_v2.zip` + MANIFEST.txt.

## Pending / BLOCKED
- BLOCKED: baseline ZIP comparison (ZIP missing); OpenSTA/sign-off STA; power/energy; SymbiYosys (Yosys SAT used instead).
- UNVERIFIED: ModelSim 10.0c compile/run, PowerShell script.
- Open: core formal beyond depth 12; SLT/shift semantics are intentional (unsigned / full-width).

## Unresolved issues
None in RTL. See FINAL_REPORT.md sec. 11.

## Next action
Run `python3 scripts/compare_baseline.py <OoO-Execution-Engine.zip>` locally; if it reports functional differences, re-run `bash scripts/run_regression.sh` against that revision.

## Integrity
Final check 2026-12-09: `sha256sum -c` of all 158 pre-existing files (original project, optimized_v1, OoO_optimized_v1.zip) = ALL UNCHANGED; no new or missing files outside final_v2/.
