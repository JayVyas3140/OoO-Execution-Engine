// execution_unit_opt: single non-pipelined ALU wrapper, EXEC_LATENCY cycles.
// Changes vs original:
//  * 'integer' cycle counter -> minimal-width counter.
//  * New output 'can_accept': high when idle OR in the final execution
//    cycle. A new instruction is latched on the same edge the current
//    result is captured, removing the 1-cycle idle bubble (occupancy
//    4 -> 3 cycles per instruction). Per-instruction latency is unchanged:
//    result_enable pulses EXEC_LATENCY edges after the issue edge.
//  * 'busy' keeps its original meaning (an instruction is executing).
module execution_unit_opt #(
    parameter integer EXEC_LATENCY = 3
) (
    input  logic        clk,
    input  logic        reset,
    input  logic        issue_enable,
    input  logic [2:0]  issue_opcode,
    input  logic [31:0] issue_vj,
    input  logic [31:0] issue_vk,
    input  logic [2:0]  issue_rob_tag,
    output logic        busy,
    output logic        can_accept,
    output logic        result_enable,
    output logic [31:0] result,
    output logic [2:0]  result_tag
);
    localparam integer CW = (EXEC_LATENCY < 2) ? 1 : $clog2(EXEC_LATENCY + 1);

    logic [2:0]    opcode_reg;
    logic [31:0]   vj_reg, vk_reg;
    logic [2:0]    rob_tag_reg;
    logic [CW-1:0] cycle_count;
    logic          last_cycle;
    logic [31:0]   alu_result;
    logic [2:0]    alu_result_tag;

    alu_opt alu_unit (
        .enable        (busy),
        .A             (vj_reg),
        .B             (vk_reg),
        .opcode        (opcode_reg),
        .rob_tag       (rob_tag_reg),
        .result_enable (),
        .result        (alu_result),
        .result_tag    (alu_result_tag)
    );

    assign last_cycle = busy && (cycle_count == CW'(1));
    assign can_accept = !busy || last_cycle;

    always_ff @(posedge clk) begin
        if (reset) begin
            busy          <= 1'b0;
            cycle_count   <= '0;
            result_enable <= 1'b0;
            result        <= 32'd0;
            result_tag    <= 3'd0;
            opcode_reg    <= 3'd0;
            vj_reg        <= 32'd0;
            vk_reg        <= 32'd0;
            rob_tag_reg   <= 3'd0;
        end else begin
            result_enable <= 1'b0;

            if (busy && !last_cycle)
                cycle_count <= cycle_count - CW'(1);

            if (last_cycle) begin
                result        <= alu_result;
                result_tag    <= alu_result_tag;
                result_enable <= 1'b1;
                busy          <= 1'b0;
            end

            if (can_accept && issue_enable) begin   // overrides busy <= 0
                busy        <= 1'b1;
                opcode_reg  <= issue_opcode;
                vj_reg      <= issue_vj;
                vk_reg      <= issue_vk;
                rob_tag_reg <= issue_rob_tag;
                cycle_count <= CW'(EXEC_LATENCY);
            end
        end
    end
endmodule
