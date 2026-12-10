// Formal-only wrappers: expose control outputs only so the data path (vj/vk/opcode/...) is pruned
// from the SMT model (properties are control properties; data correctness is covered by simulation).
module f_rs #(parameter integer AGE_ORDER = 1) (
    input clk, input reset, input dispatch_enable, input dispatch_qj_valid, input [2:0] dispatch_qj,
    input dispatch_qk_valid, input [2:0] dispatch_qk, input [2:0] dispatch_rob_tag,
    input cdb_enable, input [2:0] cdb_tag, input issue_allow,
    output dispatch_ready, output issue_enable, output [2:0] issue_rob_tag );
    reservation_station_v2 #(.AGE_ORDER(AGE_ORDER)) u (
        .clk(clk), .reset(reset), .dispatch_enable(dispatch_enable), .dispatch_opcode(3'd0),
        .dispatch_vj(32'd0), .dispatch_vk(32'd0), .dispatch_qj_valid(dispatch_qj_valid), .dispatch_qj(dispatch_qj),
        .dispatch_qk_valid(dispatch_qk_valid), .dispatch_qk(dispatch_qk), .dispatch_rob_tag(dispatch_rob_tag),
        .cdb_enable(cdb_enable), .cdb_tag(cdb_tag), .cdb_value(32'd0), .issue_allow(issue_allow),
        .dispatch_ready(dispatch_ready), .issue_enable(issue_enable), .issue_opcode(), .issue_vj(), .issue_vk(),
        .issue_rob_tag(issue_rob_tag) );
endmodule
