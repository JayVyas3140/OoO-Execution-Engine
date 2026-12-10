#!/usr/bin/env bash
# Primary formal flow: Yosys built-in SAT engine (bounded model check + temporal induction, base case from the
# all-zero reset state). The SMT route (run_formal.sh, z3/yosys-smtbmc) works for rob/rat/rf/eu but z3 and cvc4 do not
# terminate on the reservation-station/core models, so this script is used for all targets.
# Properties: `ifdef FORMAL blocks inside rtl/*_v2.sv. Usage: bash formal/run_formal_sat.sh [targets]  (RTLDIR=... for mutants)
set -uo pipefail
F="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; B="$F/formal/build"; mkdir -p "$B"; SUM="${SUM:-$F/results/formal_sat_summary.tsv}"
RTLDIR=${RTLDIR:-$F/rtl}
[ -s "$SUM" ] || printf "target\tscope\tbmc_depth\tinduction_maxsteps\tresult\tseconds\n" > "$SUM"
declare -A TOP=( [rob]=reorder_buffer_v2 [rat]=rat_v2 [rs]=f_rs [rs_age0]=f_rs [eu]=execution_unit_v2 [rf]=register_file_v2 [core]=ooo_core_v2 )
declare -A SC=( [rob]="ROB (CDB env assumed)" [rat]="RAT" [rs]="RS oldest-first" [rs_age0]="RS fixed-priority" [eu]="Execution unit" [rf]="Register file" [core]="Top level (flattened, all props asserted)" )
declare -A BMC=( [rob]=30 [rat]=30 [rs]=30 [rs_age0]=30 [eu]=30 [rf]=20 [core]=12 )
declare -A IND=( [rob]=25 [rat]=6 [rs]=20 [rs_age0]=20 [eu]=15 [rf]=6 [core]=0 )
for t in ${*:-rob rat rs rs_age0 eu rf core}; do
  top=${TOP[$t]}; t0=$SECONDS; defs="-DFORMAL"; [ "$t" = core ] && defs="$defs -DFORMAL_CORE"
  chp=""; [ "$t" = rs_age0 ] && chp="-chparam AGE_ORDER 0"; [ "$t" = rs ] && chp="-chparam AGE_ORDER 1"
  pre="read_verilog -formal -sv $defs $RTLDIR/*.sv $F/formal/f_wrappers.sv; hierarchy -check -top $top $chp; proc; flatten; memory_map; opt -fast; async2sync; dffunmap; opt_clean"
  timeout 1700 yosys -p "$pre; sat -seq ${BMC[$t]} -set-assumes -prove-asserts -set-init-zero -verify -timeout 1500" > "$B/$t.sat_bmc.log" 2>&1; rb=$?
  if grep -q "SAT proof finished - no model found: SUCCESS" "$B/$t.sat_bmc.log"; then bres="BMC-PASS(depth ${BMC[$t]})"; elif grep -q "FAIL" "$B/$t.sat_bmc.log"; then bres="BMC-FAIL(counterexample)"; else bres="BMC-INCONCLUSIVE(rc=$rb)"; fi
  if [ "${IND[$t]}" -eq 0 ]; then ires="induction not attempted (bounded only; depth 16 timed out >280 s)"; else
  timeout 1700 yosys -p "$pre; sat -tempinduct -maxsteps ${IND[$t]} -set-assumes -prove-asserts -set-init-zero -verify -timeout 1500" > "$B/$t.sat_ind.log" 2>&1
  if grep -q "Induction step proven: SUCCESS" "$B/$t.sat_ind.log"; then k=$(grep -c 'induction step' "$B/$t.sat_ind.log"); ires="PROVEN(induction length $k)"; elif grep -q "FAIL" "$B/$t.sat_ind.log"; then ires="IND-FAIL"; else ires="INDUCTION-NOT-ESTABLISHED"; fi; fi
  printf "%s\t%s\t%s\t%s\t%s | %s\t%s\n" "$t" "${SC[$t]}" "${BMC[$t]}" "${IND[$t]}" "$bres" "$ires" "$((SECONDS-t0))" | tee -a "$SUM"
done
