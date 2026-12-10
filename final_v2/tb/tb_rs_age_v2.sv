`timescale 1ns/1ps
// Directed test of reservation_station_v2 issue order. With AGE_ORDER=1 the oldest ready
// entry must issue first even when a newer op sits in a lower-index slot; with -DAGE0
// the original fixed lowest-index order is expected (documents the starvation case).
module tb_rs_age_v2;
`ifdef AGE0
    localparam int AGE = 0;
`else
    localparam int AGE = 1;
`endif
    logic clk = 0, reset = 1, dis = 0, allow = 0; logic [2:0] opc = 0, tag = 0; logic [31:0] vj = 0, vk = 0;
    logic dr, ie; logic [2:0] io, it; logic [31:0] ivj, ivk; int errs = 0;
    always #5 clk = ~clk;
    reservation_station_v2 #(.AGE_ORDER(AGE)) dut (.clk, .reset, .dispatch_enable(dis), .dispatch_opcode(opc),
        .dispatch_vj(vj), .dispatch_vk(vk), .dispatch_qj_valid(1'b0), .dispatch_qj(3'd0), .dispatch_qk_valid(1'b0), .dispatch_qk(3'd0),
        .dispatch_rob_tag(tag), .cdb_enable(1'b0), .cdb_tag(3'd0), .cdb_value(32'd0), .issue_allow(allow),
        .dispatch_ready(dr), .issue_enable(ie), .issue_opcode(io), .issue_vj(ivj), .issue_vk(ivk), .issue_rob_tag(it));
    task automatic put(input logic [2:0] t);
        @(negedge clk); dis = 1; tag = t; vj = t; vk = t; @(posedge clk); @(negedge clk); dis = 0;
    endtask
    task automatic take(input string m, input logic [2:0] exp);
        @(negedge clk); allow = 1; #1;
        if (!ie || it !== exp) begin errs++; $display("ERROR: %s issued tag %0d (enable=%b), expected %0d", m, it, ie, exp); end
        @(posedge clk); @(negedge clk); allow = 0;
    endtask
    initial begin
        repeat (2) @(posedge clk); @(negedge clk); reset = 0;
        put(3'd1); put(3'd2); put(3'd3);          // A,B,C -> entries 0,1,2 (ages 1<2<3)
        take("A first", 3'd1);                     // entry 0 freed
        put(3'd4);                                 // D -> entry 0 (lowest free), youngest
        if (AGE) begin take("B (oldest)", 3'd2); take("C", 3'd3); take("D (youngest)", 3'd4); end
        else     begin take("D (fixed prio, bypasses B/C)", 3'd4); take("B", 3'd2); take("C", 3'd3); end
        // wrap-around of ages: fill all four, drain in age order again
        put(3'd5); put(3'd6); put(3'd7); put(3'd0);
        take("age 5", 3'd5); put(3'd1); take(AGE ? "age 6" : "slot0 reuse", AGE ? 3'd6 : 3'd1);
        $display("%s tb_rs_age_v2 AGE_ORDER=%0d", errs ? "ERROR:" : "PASS:", AGE);
        $display("TB_RESULT: %s", errs ? "FAIL" : "PASS"); $finish;
    end
    initial begin #100000; $display("ERROR: TIMEOUT"); $display("TB_RESULT: FAIL"); $finish; end
endmodule
