Synthesis/timing constraints used identically for every design:
- Library: SkyWater sky130_fd_sc_hd tt_025C_1v80 (liberty, 428 cells), fetched from
  https://raw.githubusercontent.com/efabless/skywater-pdk-libs-sky130_fd_sc_hd/master/timing/sky130_fd_sc_hd__tt_025C_1v80.lib
  (sha256 8e78e14442062dba34d414fca6490b2f6b96038d4510d1438ca44fee31487135; NOT bundled, 12.8 MB).
  Set LIB=/path/to/it before running synthesis/run_synth.sh.
- ABC delay target D = 3000 ps (abc -D), same abc script (abc_timing.script) for all designs.
- Timing = ABC `stime` on the mapped netlist: pre-layout, no wire load, no clock tree/skew, default
  output load, flop clk->Q/setup taken from the liberty. It is NOT OpenSTA/sign-off (OpenSTA could not be installed:
  github.com is blocked from the sandbox). Use only for relative comparison.
