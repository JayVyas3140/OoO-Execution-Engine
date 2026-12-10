#!/usr/bin/env python3
"""Create an adapted copy of the ORIGINAL tb_ooo_core.sv for ooo_core_v2: the hierarchical register preloads
(dut.rf.registers[n] = v) are replaced by writes through the new init_* port; everything else is untouched.
Usage: gen_ooo_core_tb_v2.py <original tb_ooo_core.sv> <output file>   (output must not exist yet)"""
import re, sys, os
src, dst = sys.argv[1:3]
if os.path.exists(dst): sys.exit("refusing to overwrite " + dst)
s = open(src, "rb").read().decode().replace("\r", "")
s = s.replace("module tb_ooo_core;", "module tb_ooo_core_v2;", 1)
s = s.replace("    ooo_core dut (", "    ooo_core_v2 dut (\n        .init_valid(init_valid), .init_ready(init_ready), .init_addr(init_addr), .init_data(init_data),", 1)
decl = """
    logic init_valid = 0, init_ready; logic [4:0] init_addr = 0; logic [31:0] init_data = 0;
    task rf_init(input [4:0] a, input [31:0] d);
    begin @(negedge clk); init_valid = 1; init_addr = a; init_data = d;
          do @(posedge clk); while (!init_ready); @(negedge clk); init_valid = 0; end
    endtask
"""
s = s.replace("    // Log of committed results", decl + "\n    // Log of committed results", 1)
s, n = re.subn(r"dut\.rf\.registers\[(\d+)\]\s*=(?!=)\s*([^;]+);", r"rf_init(\1, \2);", s)
open(dst, "w").write(s)
print(f"{n} preloads converted -> {dst}")
