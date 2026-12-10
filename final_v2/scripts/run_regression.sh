#!/usr/bin/env bash
# final_v2 regression. Usage: bash scripts/run_regression.sh [-i base|v1|v2|v2age0|all] [-t SECONDS]
# * Needs Icarus Verilog >= 12. Never writes outside final_v2/ (new run dir per invocation).
# * Exit status = number of failed tests (0 = all passed). Compile errors, simulator non-zero
#   exit, timeouts, missing "$finish", any ERROR/FAIL/TIMEOUT line, or a PASS count that
#   differs from the baseline run of the same unit testbench all count as FAIL.
# * Seeds are compile-time constants inside tb_final_core.sv (reproducible): directed seed 31,
#   random seeds 1..10 (programs) + 101..110 (register values), bench seeds 21..26, reset 40..44,60..64.
set -uo pipefail
F="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; P="$(dirname "$F")"
BL="${OOO_BASELINE:-$P/optimization_baseline}"  # exact optimization baseline (hash-verified); override with OOO_BASELINE
IMPLS="all"; TMO=300
while getopts "i:t:" o; do case $o in i) IMPLS=$OPTARG;; t) TMO=$OPTARG;; *) exit 64;; esac; done
[ "$IMPLS" = all ] && IMPLS="base v1 v2 v2age0"
RUN="$F/results/run_$(date -u +%Y%m%dT%H%M%SZ)"; mkdir -p "$RUN/logs" "$RUN/build" "$RUN/tbgen"
SUM="$RUN/summary.tsv"; printf "impl\ttest\tstatus\tpass_checks\tfail_lines\tseconds\tlog\n" > "$SUM"
{ echo "date_utc=$(date -u +%FT%TZ)"; iverilog -V 2>&1 | head -1; vvp -V 2>&1 | head -1; command -v yosys >/dev/null && yosys -V; uname -sr; } > "$RUN/tool_versions.txt"
echo "$RUN" > "$F/results/latest_run.txt"
MODS="alu rat reservation_station reorder_buffer issue_unit execution_unit"
rtl_of() { case $1 in base) echo "$BL/rtl/*.sv";; v1) echo "$P/optimized_v1/rtl/*.sv";; *) echo "${V2RTL:-$F/rtl}/*.sv";; esac; }
suffix_of() { case $1 in base) echo "";; v1) echo "_opt";; *) echo "_v2";; esac; }
declare -A BASEPASS
FAILS=0
# run_one impl test iverilog_args...
run_one() {
  local impl=$1 test=$2; shift 2
  local b="$RUN/build/${impl}_$test.vvp" l="$RUN/logs/${impl}_$test.log" st=PASS t0=$SECONDS
  if ! iverilog -g2012 -o "$b" "$@" > "$RUN/logs/${impl}_$test.compile.log" 2>&1; then
    st="FAIL(compile)"; : > "$l"
  else
    timeout "$TMO" vvp -n "$b" > "$l" 2>&1; local rc=$?
    [ $rc -eq 124 ] && st="FAIL(timeout)"; [ $rc -ne 0 ] && [ $rc -ne 124 ] && st="FAIL(rc=$rc)"
    grep -q '\$finish called' "$l" || { [ "$st" = PASS ] && st="FAIL(no-finish)"; }
  fi
  local pc fc; pc=$(grep -c 'PASS' "$l"); fc=$(grep -cE '(^|[^A-Za-z])(ERROR|FAIL|TIMEOUT|MISMATCH)' "$l")
  [ "$fc" -gt 0 ] && [ "$st" = PASS ] && st="FAIL(assert)"
  grep -q 'TB_RESULT: FAIL' "$l" && st="FAIL(TB_RESULT)"
  # same unit TB must hit the same number of PASS checks as on the baseline
  if [ "$impl" = base ]; then BASEPASS[$test]=$pc
  elif [ -n "${BASEPASS[$test]:-}" ] && [ "$pc" != "${BASEPASS[$test]}" ] && [[ "$test" == tb_* ]]; then st="FAIL(pass-count $pc!=${BASEPASS[$test]})"; fi
  [ "$st" != PASS ] && FAILS=$((FAILS+1))
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\n" "$impl" "$test" "$st" "$pc" "$fc" "$((SECONDS-t0))" "${l#$F/}" >> "$SUM"
}
for impl in $IMPLS; do
  case $impl in v2age0) ir=v2;; *) ir=$impl;; esac
  s=$(suffix_of "$ir"); RTL=$(rtl_of "$ir")
  case $impl in
    base) D=-DIMPL_BASE;; v1) D=-DIMPL_V1;; v2) D=-DIMPL_V2;; v2age0) D="-DIMPL_V2 -DAGE0";; esac
  # integrated reference-model regression (+ benchmarks)
  run_one "$impl" integrated $D -s tb_final_core $RTL "$F/tb/tb_final_core.sv"
  [ "$impl" = v2age0 ] && { run_one "$impl" rs_age_directed -DAGE0 -s tb_rs_age_v2 $RTL "$F/tb/tb_rs_age_v2.sv"; continue; }
  # unit testbenches: originals unchanged; per-impl adapted copies are generated in the run dir
  for m in $MODS; do
    if [ "$impl" = base ]; then tb="$BL/tb/tb_$m.sv"; top="tb_$m"
    else tb="$RUN/tbgen/tb_${m}${s}.sv"; top="tb_${m}${s}"
         sed -E "s/^(\s*)${m}(\s+(dut|#))/\1${m}${s}\2/; s/\btb_${m}\b/${top}/g" "$BL/tb/tb_$m.sv" > "$tb"; fi
    run_one "$impl" "tb_$m" -s "$top" $RTL "$tb"
  done
  if [ "$impl" = base ]; then run_one base tb_register_file -s tb_register_file $RTL "$BL/tb/tb_register_file.sv"; run_one base tb_ooo_core -s tb_ooo_core $RTL "$BL/tb/tb_ooo_core.sv"
  elif [ "$impl" = v1 ]; then
    for m in register_file ooo_core; do sed -E "s/^(\s*)${m}(\s+(dut|#))/\1${m}_opt\2/; s/\btb_${m}\b/tb_${m}_opt/g" "$BL/tb/tb_$m.sv" > "$RUN/tbgen/tb_${m}_opt.sv"
      run_one v1 "tb_$m" -s "tb_${m}_opt" $RTL "$RUN/tbgen/tb_${m}_opt.sv"; done
  else
    python3 -I "$F/scripts/gen_ooo_core_tb_v2.py" "$BL/tb/tb_ooo_core.sv" "$RUN/tbgen/tb_ooo_core_v2.sv" > /dev/null && run_one v2 tb_ooo_core -s tb_ooo_core_v2 $RTL "$RUN/tbgen/tb_ooo_core_v2.sv"
    run_one v2 tb_register_file_v2 -s tb_register_file_v2 $RTL "$F/tb/tb_register_file_v2.sv"
    run_one v2 rs_age_directed -s tb_rs_age_v2 $RTL "$F/tb/tb_rs_age_v2.sv"
    run_one v2 obs_equiv -s tb_obs_equiv $BL/rtl/*.sv "$F/baseline_synth/ooo_core_obs.sv" "$F/tb/tb_obs_equiv.sv"
  fi
done
command -v python3 >/dev/null && python3 -I "$F/scripts/make_tables.py" "$RUN" > "$RUN/tables.md" 2>>"$RUN/logs/tables.err"
if command -v column >/dev/null; then column -t -s"$(printf "\t")" "$SUM"; else cat "$SUM"; fi; echo "failures: $FAILS  (run dir: ${RUN#$F/})"
exit $FAILS
