# final_v2: OoO Execution Engine, final verified RTL

```
final_v2/
├── rtl/                 final RTL (8 modules, *_v2.sv, top: ooo_core_v2)
├── baseline_synth/      ooo_core_obs.sv: original core + commit_* ports only (fair synthesis baseline)
├── tb/                  tb_final_core (reference-model regression, 3 designs), tb_register_file_v2, tb_rs_age_v2, tb_obs_equiv
├── formal/              Yosys SAT/SMT scripts (run_formal_sat.sh primary), f_wrappers.sv, alu_equiv.sh, logs in build/
├── scripts/             run_regression.sh/.ps1, mutation_check.sh, compare_baseline.py, make_tables.py, modelsim_v2.do
├── synthesis/           run_synth.sh, make_synth_table.py, out/ (stats, logs, netlists), synth_summary.md/.csv
├── constraints/         abc_timing.script, README.md (library + target)
├── results/             canonical run (see canonical_run.txt), formal/mutation summaries, hashes
├── FINAL_REPORT.md  PROGRESS.md  README.md  MANIFEST.txt
```
Original project and `optimized_v1/` are untouched (hashes in `results/preexisting_hashes.sha256`).

## Linux / macOS (Icarus Verilog >= 12)
```
bash scripts/run_regression.sh                 # base, v1, v2, v2age0; exit code = #failed tests; new run dir each time
bash scripts/run_regression.sh -i v2 -t 600    # one design, 600 s per-test timeout
bash scripts/mutation_check.sh                 # injects 10 bugs into a copy of the RTL; all must be KILLED
bash formal/run_formal_sat.sh                  # Yosys (needs yosys >= 0.33); BMC + k-induction, writes results/formal_sat_summary.tsv
bash formal/alu_equiv.sh                       # ALU original == alu_opt == alu_v2 (SAT miter)
LIB=/path/sky130_fd_sc_hd__tt_025C_1v80.lib bash synthesis/run_synth.sh && python3 synthesis/make_synth_table.py
python3 scripts/compare_baseline.py <your OoO-Execution-Engine.zip or folder>   # baseline identity check (Phase 1)
```
Manual compile/run of the core regression:
```
iverilog -g2012 -DIMPL_V2 -s tb_final_core -o v2.vvp rtl/*.sv tb/tb_final_core.sv && vvp -n v2.vvp
#   -DIMPL_BASE ../optimization_baseline/rtl/*.sv   -DIMPL_V1 ../optimized_v1/rtl/*.sv   -DAGE0 selects the fixed-priority RS
```
Pass criteria: `TB_RESULT: PASS`, no `ERROR`/`FAIL` line, `$finish` reached. Seeds are constants in the testbench.

## Windows
- Icarus: install Icarus Verilog for Windows, run `powershell -ExecutionPolicy Bypass -File scripts\run_regression.ps1` (**not executed here: unverified**).
- ModelSim: `vsim -c -do scripts/modelsim_v2.do` from `final_v2` (**not executed here: unverified**).
  Manual: `vlib work`, `vlog -sv rtl/*.sv`, `vlog -sv +define+IMPL_V2 tb/tb_final_core.sv`, `vsim -c work.tb_final_core -do "run -all; quit -f"`.
- Yosys on Windows: use WSL or OSS CAD Suite; commands are in `synthesis/run_synth.sh` and `formal/run_formal_sat.sh`.

## Older simulators (ModelSim-Altera 10.0c): constructs to watch (compat NOT verified)
- RTL: `always_comb/always_ff/logic` (SV-2005), `'0` fill literals (rat_v2, reorder_buffer_v2), `$clog2` (execution_unit_v2),
  unpacked arrays of vectors with 2-D bit selects (`older[j][i]` in reservation_station_v2), `localparam [W-1:0]`.
  Loop variables are plain `integer`; no `unique`, `int`, interfaces or packages in RTL. `` `ifdef FORMAL `` blocks are skipped.
- Testbenches (`tb_final_core.sv` and friends): `string`, `$sformatf`, `int`, automatic tasks/functions with `return`, `do..while`,
  `fork/join`, `wait`, size casts `3'(x)`, implicit `.name` port connections. These need a full SystemVerilog simulator; ModelSim 10.0c
  may reject them. The original (plain Verilog-style) unit benches are used unchanged on the RTL.
- If `'0` or `$clog2` is rejected, replace by `{N{1'b0}}` / a constant (no behaviour change).
