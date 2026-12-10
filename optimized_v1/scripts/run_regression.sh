#!/usr/bin/env bash
# Usage: scripts/run_regression.sh   (from anywhere). Needs Icarus Verilog >= 12.
# Builds into build/, logs into results/. Never writes outside optimized_v1/.
set -u
O="$(cd "$(dirname "$0")/.." && pwd)"; P="$(dirname "$O")"
BL="${OOO_BASELINE:-$P/optimization_baseline}"  # exact optimization baseline (hash-verified); override with OOO_BASELINE
B="$O/build"; R="$O/results"; mkdir -p "$B" "$R" "$O/tb"
MODS="alu register_file rat reservation_station reorder_buffer issue_unit execution_unit ooo_core"
# 1) Generate _opt copies of the original testbenches (originals untouched).
for m in $MODS; do
  sed -E "s/^(\s*)${m}(\s+(dut|#))/\1${m}_opt\2/; s/\btb_${m}\b/tb_${m}_opt/g" \
      "$BL/tb/tb_${m}.sv" > "$O/tb/tb_${m}_opt.sv"
done
run() { # name rtl-files... ; tb is last arg
  local name=$1; shift
  if iverilog -g2012 -o "$B/$name.vvp" "$@" > "$R/$name.compile.log" 2>&1; then
    timeout 120 vvp -n "$B/$name.vvp" > "$R/$name.log" 2>&1
  else echo "COMPILE FAIL" > "$R/$name.log"; fi
  local p f; p=$(grep -c 'PASS' "$R/$name.log"); f=$(grep -cE 'ERROR|FAIL|TIMEOUT' "$R/$name.log")
  printf "%-34s PASS=%-4s FAIL=%s\n" "$name" "$p" "$f"
}
{
echo "== baseline (original RTL + original TB) =="
for m in $MODS; do run "base_$m" "$BL"/rtl/*.sv "$BL/tb/tb_$m.sv"; done
echo "== optimized (_opt RTL + adapted TB) =="
for m in $MODS; do run "opt_$m" "$O"/rtl/*.sv "$O/tb/tb_${m}_opt.sv"; done
echo "== new targeted / random tests =="
for t in "$O"/tb/tb_new_*.sv; do [ -e "$t" ] || continue
  n=$(basename "$t" .sv); run "opt_$n" "$O"/rtl/*.sv "$t"
  run "base_$n" -DBASELINE "$BL"/rtl/*.sv "$t"; done
} | tee "$R/regression_summary.txt"
