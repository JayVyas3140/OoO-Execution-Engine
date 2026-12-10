# ModelSim/Questa run script for final_v2 (UNVERIFIED: ModelSim was not available; Icarus Verilog 12 was used).
# From the final_v2 directory:   vsim -c -do scripts/modelsim_v2.do
# ModelSim-Altera 10.0c is old: if vlog rejects a construct, see the "Older simulators" list in README.md.
if {[file exists work]} {vdel -lib work -all}
vlib work
vlog -sv rtl/alu_v2.sv rtl/register_file_v2.sv rtl/rat_v2.sv rtl/reservation_station_v2.sv \
        rtl/reorder_buffer_v2.sv rtl/issue_unit_v2.sv rtl/execution_unit_v2.sv rtl/ooo_core_v2.sv
# Integrated reference-model regression (uses SystemVerilog tasks/functions/strings: needs a full-SV simulator;
# add +define+AGE0 for the fixed-priority RS variant)
vlog -sv +define+IMPL_V2 tb/tb_final_core.sv
vsim -c -t 1ps work.tb_final_core -do "run -all; quit -f"
