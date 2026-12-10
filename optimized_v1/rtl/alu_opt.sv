// alu_opt: combinational 32-bit ALU (semantics identical to original alu).
// Changes: none functional. SLT stays UNSIGNED and shifts use the full
// 32-bit B (B >= 32 gives 0) to preserve original instruction semantics.
module alu_opt (
    input  logic        enable,
    input  logic [31:0] A,
    input  logic [31:0] B,
    input  logic [2:0]  opcode,
    input  logic [2:0]  rob_tag,
    output logic        result_enable,
    output logic [31:0] result,
    output logic [2:0]  result_tag
);
    localparam logic [2:0] OP_ADD = 3'b000, OP_SUB = 3'b001, OP_AND = 3'b010,
                           OP_OR  = 3'b011, OP_XOR = 3'b100, OP_SLL = 3'b101,
                           OP_SRL = 3'b110, OP_SLT = 3'b111;

    assign result_enable = enable;
    assign result_tag    = rob_tag;

    always_comb begin
        case (opcode)
            OP_ADD: result = A + B;
            OP_SUB: result = A - B;
            OP_AND: result = A & B;
            OP_OR:  result = A | B;
            OP_XOR: result = A ^ B;
            OP_SLL: result = A << B;
            OP_SRL: result = A >> B;
            OP_SLT: result = {31'd0, (A < B)};
            default: result = 32'd0;
        endcase
    end
endmodule
