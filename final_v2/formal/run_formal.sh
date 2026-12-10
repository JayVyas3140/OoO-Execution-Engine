#!/usr/bin/env bash
# Bounded model checking + k-induction with Yosys + yosys-smtbmc (z3). SymbiYosys is not installed.
# Properties live in the RTL under `ifdef FORMAL (see rtl/*_v2.sv). Usage: bash formal/run_formal.sh [target...]
# Targets: rob rat rs rs_age0 eu rf core        Env: BMC_DEPTH_<T> overrides, SOLVER=z3|boolector
set -uo pipefail
F="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; B="$F/formal/build"; mkdir -p "$B" "$F/results"
SOLVER=${SOLVER:-z3}; SUM="$F/results/formal_summary.tsv"
[ -s "$SUM" ] || printf "target\ttop\tproperty_scope\tbmc_depth\tbmc_status\tinduction_k\tinduction_status\tseconds\n" > "$SUM"
RTLDIR=${RTLDIR:-$F/rtl}    # override to point at a mutated copy
declare -A TOP=( [rob]=reorder_buffer_v2 [rat]=rat_v2 [rs]=reservation_station_v2 [rs_age0]=reservation_station_v2 [eu]=execution_unit_v2 [rf]=register_file_v2 [core]=ooo_core_v2 )
declare -A BMC=( [rob]=30 [rat]=30 [rs]=30 [rs_age0]=30 [eu]=30 [rf]=20 [core]=14 )
declare -A IND=( [rob]=20 [rat]=4 [rs]=12 [rs_age0]=12 [eu]=12 [rf]=4 [core]=0 )
declare -A SCOPE=( [rob]="ROB invariants (CDB env assumed)" [rat]="RAT rename/commit" [rs]="RS issue/alloc/age order" [rs_age0]="RS fixed-priority variant" [eu]="EU latency/accept" [rf]="RF R0/reset" [core]="top-level, all submodule props asserted (no env assumptions)" )
T=${*:-rob rat rs rs_age0 eu rf core}
for t in $T; do
  top=${TOP[$t]}; d=${BMC[$t]}; k=${IND[$t]}; t0=$SECONDS
  eval "d=\${BMC_DEPTH_$t:-$d}" 2>/dev/null
  defs="-DFORMAL"; [ "$t" = core ] && defs="$defs -DFORMAL_CORE"
  chp=""; [ "$t" = rs_age0 ] && chp="-chparam AGE_ORDER 0"
  flat=""; [ "$t" = core ] && flat="-flatten"
  yosys -q -l "$B/$t.yosys.log" -p "read_verilog -formal -sv $defs $RTLDIR/*.sv; hierarchy -check -top $top $chp; prep -top $top $flat; async2sync; dffunmap; write_smt2 -wires $B/$t.smt2" > /dev/null 2>&1 \
     || { printf "%s\t%s\t%s\t-\tYOSYS_ERROR\t-\t-\t%s\n" "$t" "$top" "${SCOPE[$t]}" "$((SECONDS-t0))" >> "$SUM"; echo "$t: yosys error (see formal/build/$t.yosys.log)"; continue; }
  timeout 1500 yosys-smtbmc -s $SOLVER -t $d "$B/$t.smt2" > "$B/$t.bmc.log" 2>&1
  if grep -q "Status: PASSED" "$B/$t.bmc.log"; then bs="PASS(bounded)"; elif grep -q "Status: FAILED" "$B/$t.bmc.log"; then bs="FAIL(cex)"; else bs="INCONCLUSIVE"; fi
  is="-"; if [ "$k" -gt 0 ]; then
    timeout 900 yosys-smtbmc -s $SOLVER -i -t $k "$B/$t.smt2" > "$B/$t.ind.log" 2>&1
    if grep -q "Status: PASSED" "$B/$t.ind.log"; then is="PROVEN(k-induction)"; elif grep -q "Status: FAILED" "$B/$t.ind.log"; then is="NOT-INDUCTIVE/FAIL"; else is="INCONCLUSIVE"; fi; fi
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" "$t" "$top" "${SCOPE[$t]}" "$d" "$bs" "$k" "$is" "$((SECONDS-t0))" | tee -a "$SUM"
done
