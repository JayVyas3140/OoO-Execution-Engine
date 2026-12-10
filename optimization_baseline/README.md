# optimization_baseline: exact original RTL/testbenches used for optimized_v1 and final_v2

This directory is a byte-exact copy (CRLF line endings preserved) of the original design that every
optimization comparison in `optimized_v1/` and `final_v2/` was measured against.

**Why it exists:** the original files at the repository root (`rtl/`, `tb/`, `results/`) are a *different
revision* from the optimization baseline. They are kept unchanged for history; this copy makes the published
results reproducible.

Verify the hashes recorded during the optimization work:

```bash
cd optimization_baseline
sha256sum -c ../final_v2/results/baseline_rtl_tb_raw.sha256     # expect 16 x OK
```

## Differences from the repository-root originals

Compared after stripping comments and whitespace (so only code tokens are compared):

| File | Difference |
|---|---|
| `rtl/ALU.sv`, `execution_unit.sv`, `issue_unit.sv`, `register_file.sv`, `reservation_station.sv` | comments / formatting only |
| `rtl/reorder_buffer.sv` | **functional**: baseline adds ROB source-operand lookup ports (`src1/2_tag_in`, `src1/2_ready_out`, `src1/2_value_out`) with same-cycle CDB forwarding |
| `rtl/ooo_core.sv` | **functional**: baseline uses the ROB lookup to dispatch already-completed producer values (bypass), and gates RAT rename with `instr_dest != 0` (no renaming of R0) |
| `rtl/rat.sv` | **functional**: baseline orders the rename update after the commit-clear in the same `always_ff`, so a same-cycle rename wins over a commit |
| `tb/tb_reorder_buffer.sv` | connects the new ROB lookup ports (dummy signals) |
| `tb/tb_ooo_core.sv` | one stimulus synchronisation edge changed (`@(posedge clk)` → `@(negedge clk)`) |
| other `tb/*.sv` | comments / formatting only |
| `result/integration_test_results.txt` | transcript of the baseline revision (differs from root `results/`) |

All IPC, verification and synthesis figures in this repository refer to **this** baseline, not to the root files.

## Reproducing results

The `optimized_v1` and `final_v2` scripts use this directory as the original design automatically (resolved
relative to each script, so they work from any working directory). Override with `OOO_BASELINE=<dir>` to test
another copy that has `rtl/` and `tb/` subdirectories.

```bash
bash final_v2/scripts/verify_baseline.sh     # 16 x OK
bash final_v2/scripts/run_regression.sh
```
