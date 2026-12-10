// alu_v2: combinational 32-bit ALU. INTENTIONAL PROJECT-SPECIFIC SEMANTICS (not RISC-V):
//   * SLT is UNSIGNED (A < B on raw bit patterns); 0xFFFFFFFF is the largest value.
//   * SLL/SRL use the FULL 32-bit B as shift amount: B >= 32 gives 0.
//   * ADD/SUB wrap modulo 2^32 (no overflow flag).
module alu_v2 (
    input  logic        enable,
    input  logic [31:0] A,
    input  logic [31:0] B,
    input  logic [2:0]  opcode,
    input  logic [2:0]  rob_tag,
    output logic        result_enable,
    output logic [31:0] result,
    output logic [2:0]  result_tag
);
    assign result_enable = enable;
    assign result_tag    = rob_tag;

    always_comb begin
        case (opcode)
            3'b000:  result = A + B;
            3'b001:  result = A - B;
            3'b010:  result = A & B;
            3'b011:  result = A | B;
            3'b100:  result = A ^ B;
            3'b101:  result = A << B;
            3'b110:  result = A >> B;
            default: result = {31'd0, (A < B)};   // 3'b111 SLT (unsigned)
        endcase
    end
endmodule
