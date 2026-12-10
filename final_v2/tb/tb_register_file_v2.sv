`timescale 1ns/1ps
// Unit test for register_file_v2: reset-defined state, R0, masking, write/read,
// same-cycle read-during-write (async read returns OLD value), reset priority.
module tb_register_file_v2;
    logic clk = 0, reset = 1, we = 0; logic [4:0] ra1 = 0, ra2 = 0, wa = 0; logic [31:0] wd = 0, rd1, rd2;
    int errs = 0, passes = 0;
    always #5 clk = ~clk;
    register_file_v2 dut (.clk, .reset, .read_addr1(ra1), .read_addr2(ra2), .read_data1(rd1), .read_data2(rd2),
                          .write_enable(we), .write_addr(wa), .write_data(wd));
    task automatic chk(input string m, input logic [31:0] got, exp);
        if (got === exp) passes++; else begin errs++; $display("ERROR: %s got %08h exp %08h", m, got, exp); end
    endtask
    task automatic wr(input logic [4:0] a, input logic [31:0] d);
        @(negedge clk); we = 1; wa = a; wd = d; @(posedge clk); @(negedge clk); we = 0;
    endtask
    initial begin
        repeat (2) @(posedge clk); @(negedge clk); reset = 0;
        for (int r = 0; r < 32; r++) begin ra1 = r; ra2 = 31 - r; #1; chk("zero after reset", rd1, 0); chk("zero after reset p2", rd2, 0); end
        wr(5'd0, 32'hFFFFFFFF); ra1 = 0; #1; chk("R0 write ignored", rd1, 0);
        wr(5'd7, 32'h12345678); ra1 = 7; ra2 = 7; #1; chk("write/read p1", rd1, 32'h12345678); chk("write/read p2", rd2, 32'h12345678);
        // read during write: async read sees old value until the edge
        @(negedge clk); we = 1; wa = 5'd7; wd = 32'hAAAAAAAA; ra1 = 7; #1; chk("old value before edge", rd1, 32'h12345678);
        @(posedge clk); #1; chk("new value after edge", rd1, 32'hAAAAAAAA); @(negedge clk); we = 0;
        // reset clears visibility and has priority over a same-cycle write
        @(negedge clk); reset = 1; we = 1; wa = 5'd9; wd = 32'h55555555; @(posedge clk); @(negedge clk); reset = 0; we = 0;
        ra1 = 7; ra2 = 9; #1; chk("reset clears R7", rd1, 0); chk("reset beats same-cycle write", rd2, 0);
        wr(5'd7, 32'h0BADF00D); ra1 = 7; #1; chk("rewrite after reset", rd1, 32'h0BADF00D);
        if (errs == 0) $display("PASS: tb_register_file_v2 (%0d checks)", passes); else $display("ERROR: %0d failures", errs);
        $display("TB_RESULT: %s", errs == 0 ? "PASS" : "FAIL");
        $finish;
    end
    initial begin #100000; $display("ERROR: TIMEOUT"); $display("TB_RESULT: FAIL"); $finish; end
endmodule
