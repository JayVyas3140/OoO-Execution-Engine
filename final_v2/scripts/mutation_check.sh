#!/usr/bin/env bash
# Sanity check of the regression itself: inject one deliberate bug at a time into a COPY of the
# final_v2 RTL (in results/mutation_<ts>/) and confirm the testbenches FAIL ("killed").
# A surviving mutant = coverage hole. Usage: bash scripts/mutation_check.sh
set -uo pipefail
F="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; P="$(dirname "$F")"
BL="${OOO_BASELINE:-$P/optimization_baseline}"  # exact optimization baseline (hash-verified); override with OOO_BASELINE
M="$F/results/mutation_$(date -u +%Y%m%dT%H%M%SZ)"; mkdir -p "$M"; OUT="$M/mutation_results.tsv"
printf "id\tdescription\tapplied\tresult\tdetected_by\n" > "$OUT"
ONLY=${ONLY:-}
# id|file|python-regex-old|new|description|extra_tb(unit tb name or -)
mut() { # id file old new desc unit formal_target
  local id=$1 f=$2 old=$3 new=$4 desc=$5 unit=$6 ft=${7:--} d="$M/$1"
  [ -n "$ONLY" ] && [[ " $ONLY " != *" $id "* ]] && return
  mkdir -p "$d"; cp "$F"/rtl/*.sv "$d/"
  python3 -I - "$d/$f" "$old" "$new" <<'PY' || { printf "%s\t%s\tNO\t-\t-\n" "$id" "$desc" >> "$OUT"; return; }
import sys; p,o,n=sys.argv[1:4]; s=open(p).read()
if o not in s: sys.exit(1)
open(p,'w').write(s.replace(o,n,1))
PY
  local det="" tb
  iverilog -g2012 -DIMPL_V2 -s tb_final_core -o "$d/i.vvp" "$d"/*.sv "$F/tb/tb_final_core.sv" > "$d/c.log" 2>&1 && \
    { timeout 300 vvp -n "$d/i.vvp" > "$d/i.log" 2>&1; grep -qE 'TB_RESULT: PASS' "$d/i.log" && ! grep -qE '^ERROR' "$d/i.log" || det="integrated"; } || det="compile"
  iverilog -g2012 -s tb_rs_age_v2 -o "$d/a.vvp" "$d"/*.sv "$F/tb/tb_rs_age_v2.sv" > /dev/null 2>&1 && { timeout 60 vvp -n "$d/a.vvp" 2>&1 | grep -q 'TB_RESULT: PASS' || det="$det rs_age"; }
  iverilog -g2012 -s tb_register_file_v2 -o "$d/r.vvp" "$d"/*.sv "$F/tb/tb_register_file_v2.sv" > /dev/null 2>&1 && { timeout 60 vvp -n "$d/r.vvp" 2>&1 | grep -q 'TB_RESULT: PASS' || det="$det regfile_unit"; }
  if [ "$unit" != "-" ]; then m=${unit}; sed -E "s/^(\s*)${m}(\s+(dut|#))/\1${m}_v2\2/; s/\btb_${m}\b/tb_${m}_v2/g" "$BL/tb/tb_$m.sv" > "$M/${id}_tb_u.sv"
    iverilog -g2012 -s tb_${m}_v2 -o "$d/u.vvp" "$d"/*.sv "$M/${id}_tb_u.sv" > /dev/null 2>&1 && { timeout 60 vvp -n "$d/u.vvp" 2>&1 | grep -qE 'ERROR|FAIL' && det="$det unit_$m"; }; fi
  if [ "$ft" != "-" ]; then RTLDIR="$d" SUM="$d/f.tsv" bash "$F/formal/run_formal_sat.sh" "$ft" > /dev/null 2>&1; grep -q 'FAIL' "$d/f.tsv" 2>/dev/null && det="$det formal_$ft"; fi
  [ -n "$det" ] && r=KILLED || r=SURVIVED
  printf "%s\t%s\tyes\t%s\t%s\n" "$id" "$desc" "$r" "${det:--}" >> "$OUT"
}
mut M1 rat_v2.sv "mapping_valid[commit_arch] &&
                (mapping_tag[commit_arch] == commit_tag))" "mapping_valid[commit_arch])" "RAT: commit clears mapping without tag match (older commit kills newer mapping)" rat rat
mut M2 reorder_buffer_v2.sv "(!full || commit_enable)" "1'b1" "ROB: allocate even when full (overflow)" reorder_buffer rob
mut M3 register_file_v2.sv "|| !written[read_addr1])" ")" "RF: written-mask removed on port 1 (stale data after reset)" -
mut M4 reservation_station_v2.sv "vj[fi]       <= cdb_value;" "vj[fi]       <= 32'd0;" "RS: CDB wakeup writes wrong operand value" reservation_station rs
mut M5 execution_unit_v2.sv "localparam [CW-1:0] ONE = 1;" "localparam [CW-1:0] ONE = 2;" "EU: wrong final-cycle compare (latency changes)" execution_unit
mut M6 ooo_core_v2.sv "rs_dispatch_qj_valid = rat_src1_valid && !rob_src1_ready;" "rs_dispatch_qj_valid = rat_src1_valid;" "Core: ignore completed-producer bypass (deadlock)" -
mut M7 ooo_core_v2.sv "&& !reset && !init_valid;" "&& !init_valid;" "Core: instr_ready not gated during reset" -
mut M8 reservation_station_v2.sv "if (gj != gi) older[gj][gi] <= 1'b1;" "if (gj != gi) older[gi][gj] <= 1'b1;" "RS: age matrix polarity bug (not oldest-first)" - rs
mut M9 reorder_buffer_v2.sv "busy[head[2:0]]  <= 1'b0;" "busy[head[2:0]]  <= 1'b1;" "ROB: committed entry stays busy (duplicate retirement)" reorder_buffer rob
mut M10 alu_v2.sv "default: result = {31'd0, (A < B)};" "default: result = {31'd0, (\$signed(A) < \$signed(B))};" "ALU: SLT becomes signed (semantic change)" alu
column -t -s"$(printf '\t')" "$OUT" 2>/dev/null || cat "$OUT"; echo "$M" > "$F/results/latest_mutation.txt"
grep -c SURVIVED "$OUT" | xargs -I{} echo "survivors: {}"
