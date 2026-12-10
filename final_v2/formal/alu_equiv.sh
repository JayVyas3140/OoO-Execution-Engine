#!/usr/bin/env bash
# Combinational equivalence (SAT miter, all 2^70 input combinations) of the ORIGINAL alu vs alu_opt (v1) and alu_v2.
set -uo pipefail
F="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; P="$(dirname "$F")"; mkdir -p "$F/formal/build"
BL="${OOO_BASELINE:-$P/optimization_baseline}"  # exact optimization baseline (hash-verified); override with OOO_BASELINE
for t in "alu_opt:$P/optimized_v1/rtl/alu_opt.sv" "alu_v2:$F/rtl/alu_v2.sv"; do n=${t%%:*}; f=${t#*:}
  timeout 280 yosys -p "read_verilog -sv $BL/rtl/ALU.sv; rename alu gold; read_verilog -sv $f; rename $n gate; proc; flatten; opt_clean; miter -equiv -flatten -make_assert gold gate miter; hierarchy -top miter; opt -fast; sat -verify -prove-asserts -timeout 250 miter" > "$F/formal/build/equiv_$n.log" 2>&1
  r=$(grep -E "SUCCESS|FAIL|Timeout|timeout" "$F/formal/build/equiv_$n.log" | tail -1); printf "alu(original) == %s : %s\n" "$n" "${r:-NO RESULT}"
done
