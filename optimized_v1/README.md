# optimized_v1: optimized OoO Execution Engine

```
optimized_v1/
├── rtl/        alu_opt, register_file_opt, rat_opt, reservation_station_opt,
│               reorder_buffer_opt, issue_unit_opt, execution_unit_opt, ooo_core_opt (.sv)
├── tb/         tb_<module>_opt.sv (generated from ../optimization_baseline/tb by the script)
│               tb_new_core_random.sv (reference-model regression, runs on both cores)
├── scripts/    run_regression.sh
├── build/      compiled simulation images
├── results/    logs, regression_summary.txt, baseline_hashes.sha256
├── REVIEW.md   findings, baseline vs optimized, integrity
└── PROGRESS.md checkpoint
```

Interface change: `ooo_core_opt` adds outputs `commit_valid`, `commit_dest[4:0]`, `commit_value[31:0]`,
`commit_tag[2:0]`. All other ports and all sub-module ports are unchanged, except that `execution_unit_opt`
adds the output `can_accept`.

## Supported tools
- Icarus Verilog 12 (`-g2012`), used for all results.
- ModelSim / Questa: the RTL is plain SV-2012 and should compile with `vlog -sv` (not run here).

## Compile (Icarus)
```
cd optimized_v1
iverilog -g2012 -o build/core.vvp rtl/*.sv tb/tb_ooo_core_opt.sv
vvp -n build/core.vvp
```

## Full regression (baseline + optimized + new tests)
```
bash optimized_v1/scripts/run_regression.sh
```
This regenerates the `_opt` testbench copies, runs the 8 original TBs on the original RTL and on `_opt`,
then runs `tb_new_core_random.sv` on both (the baseline with `-DBASELINE`).
Summary: `results/regression_summary.txt`.

## ModelSim (optimized core)
```
vlib work
vlog -sv rtl/*.sv tb/tb_ooo_core_opt.sv
vsim -c work.tb_ooo_core_opt -do "run -all; quit"
```
For the random test on the original core: `vlog -sv +define+BASELINE ../optimization_baseline/rtl/*.sv tb/tb_new_core_random.sv`.

## Integrity check of original files
```
cd <project root> && sha256sum -c --quiet optimized_v1/results/baseline_hashes.sha256
```
