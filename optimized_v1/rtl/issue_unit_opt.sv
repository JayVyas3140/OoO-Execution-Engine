// issue_unit_opt: combinational pass-through (selection is in the RS).
// Kept as a module to preserve the original hierarchy; synthesises to wires.
module issue_unit_opt (
    input  logic        rs_issue_enable,
    input  logic [2:0]  rs_opcode,
    input  logic [31:0] rs_vj,
    input  logic [31:0] rs_vk,
    input  logic [2:0]  rs_rob_tag,
    output logic        issue_enable,
    output logic [2:0]  issue_opcode,
    output logic [31:0] issue_vj,
    output logic [31:0] issue_vk,
    output logic [2:0]  issue_rob_tag
);
    assign issue_enable  = rs_issue_enable;
    assign issue_opcode  = rs_opcode;
    assign issue_vj      = rs_vj;
    assign issue_vk      = rs_vk;
    assign issue_rob_tag = rs_rob_tag;
endmodule
