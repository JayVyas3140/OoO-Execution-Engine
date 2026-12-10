#!/usr/bin/env bash
# Yosys generic + sky130 technology synthesis of the three cores with IDENTICAL settings.
# Usage: LIB=/path/sky130_fd_sc_hd__tt_025C_1v80.lib bash synthesis/run_synth.sh
set -uo pipefail
F="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; P="$(dirname "$F")"; O="$F/synthesis/out"; mkdir -p "$O"
BL="${OOO_BASELINE:-$P/optimization_baseline}"  # exact optimization baseline (hash-verified); override with OOO_BASELINE
LIB=${LIB:?set LIB to the sky130 liberty file}; D=${D:-3000}
DONT=""
# name | top | files
declare -A TOP=( [base]=ooo_core_obs [v1]=ooo_core_opt [v2]=ooo_core_v2 [v2age0]=ooo_core_v2 )
declare -A FILES=( [base]="$BL/rtl/*.sv $F/baseline_synth/ooo_core_obs.sv" [v1]="$P/optimized_v1/rtl/*.sv" [v2]="$F/rtl/*.sv" [v2age0]="$F/rtl/*.sv" )
# cone wrappers: expose a single output so that only its fan-in cone is synthesized
wrap() { # impl cone -> file
  local impl=$1 cone=$2 f="$O/${1}_cone_${2}.sv" top=${TOP[$1]}
  local params=""; [ "$impl" = v2age0 ] && params="#(.AGE_ORDER(0))"
  local init=""; case $impl in v2|v2age0) init=", .init_valid(init_valid), .init_ready(), .init_addr(init_addr), .init_data(init_data)";; esac
  local initp=""; case $impl in v2|v2age0) initp="input init_valid, input [4:0] init_addr, input [31:0] init_data,";; esac
  local out=""; case $cone in
    ready)  out="output instr_ready"; cn=".instr_ready(instr_ready), .commit_valid(), .commit_dest(), .commit_value(), .commit_tag()";;
    commit) out="output commit_valid, output [4:0] commit_dest, output [31:0] commit_value, output [2:0] commit_tag"; cn=".instr_ready(), .commit_valid(commit_valid), .commit_dest(commit_dest), .commit_value(commit_value), .commit_tag(commit_tag)";; esac
  cat > "$f" <<EOT
module ${impl}_cone_${cone} ( input clk, input reset, input instr_valid, input [2:0] instr_opcode, input [4:0] instr_src1, input [4:0] instr_src2, input [4:0] instr_dest, $initp $out );
  $top $params u ( .clk(clk), .reset(reset), .instr_valid(instr_valid), .instr_opcode(instr_opcode), .instr_src1(instr_src1), .instr_src2(instr_src2), .instr_dest(instr_dest), $cn $init );
endmodule
EOT
  echo "$f"
}
run() { # impl tag topmodule extra_files
  local impl=$1 tag=$2 top=$3 extra=${4:-} chp=""; [ "$impl" = v2age0 ] && [ -z "$extra" ] && chp="-chparam AGE_ORDER 0"
  local pre="$O/${impl}_${tag}"
  yosys -q -l "$pre.log" -p "
    read_verilog -sv ${FILES[$impl]} $extra
    hierarchy -check -top $top $chp
    synth -flatten -top $top
    check -assert
    tee -o $pre.generic.stat stat
    design -save gen
    dfflegalize -cell \$_DFF_P_ x
    dfflibmap -liberty $LIB
    abc -liberty $LIB -script $F/constraints/abc_timing.script -D $D $DONT
    opt_clean -purge
    tee -o $pre.tech.stat stat -liberty $LIB
    write_verilog -noattr $pre.netlist.v
    design -load gen
    abc -lut 4
    tee -o $pre.lut4.stat stat
  " > /dev/null 2>&1 || echo "yosys FAILED for $impl/$tag (see $pre.log)"
  grep -E "ABC: (WireLoad|Start-point|End-point)|Delay =" "$pre.log" | tail -4 > "$pre.sta.txt"
}
for impl in ${*:-base v1 v2 v2age0}; do
  run "$impl" full "${TOP[$impl]}"
  for cone in ready commit; do w=$(wrap "$impl" "$cone"); run "$impl" "cone_$cone" "${impl}_cone_${cone}" "$w"; done
  echo "done $impl"
done
