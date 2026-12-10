// execution_unit_v2: single non-pipelined ALU wrapper, EXEC_LATENCY cycles.
// can_accept = idle OR final execution cycle: next instruction is latched on
// the same edge the result is registered (no idle bubble). Latency unchanged.
module execution_unit_v2 #(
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
    localparam [CW-1:0] LAT = EXEC_LATENCY;
    localparam [CW-1:0] ONE = 1;

    logic [2:0]    opcode_reg;
    logic [31:0]   vj_reg, vk_reg;
    logic [2:0]    rob_tag_reg;
    logic [CW-1:0] cycle_count;
    logic          last_cycle;
    logic [31:0]   alu_result;
    logic [2:0]    alu_result_tag;

    alu_v2 alu_unit (
        .enable(busy), .A(vj_reg), .B(vk_reg), .opcode(opcode_reg), .rob_tag(rob_tag_reg),
        .result_enable(), .result(alu_result), .result_tag(alu_result_tag)
    );

    assign last_cycle = busy && (cycle_count == ONE);
    assign can_accept = !busy || last_cycle;

    always_ff @(posedge clk) begin
        if (reset) begin
            busy          <= 1'b0;
            cycle_count   <= {CW{1'b0}};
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
                cycle_count <= cycle_count - ONE;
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
                cycle_count <= LAT;
            end
        end
    end

`ifdef FORMAL
    reg f_pv = 1'b0, f_reset_q = 1'b0, f_busy_q = 1'b0, f_last_q = 1'b0;
    reg [2:0] f_opc_q, f_tag_q; reg [31:0] f_vj_q, f_vk_q;
    reg [EXEC_LATENCY:0] f_sh = {(EXEC_LATENCY+1){1'b0}};          // accept history
    wire f_accept = can_accept && issue_enable;
    always @(posedge clk) begin
        f_pv <= 1'b1; f_reset_q <= reset; f_busy_q <= busy; f_last_q <= last_cycle;
        f_opc_q <= opcode_reg; f_tag_q <= rob_tag_reg; f_vj_q <= vj_reg; f_vk_q <= vk_reg;
        if (reset) f_sh <= {(EXEC_LATENCY+1){1'b0}}; else f_sh <= {f_sh[EXEC_LATENCY-1:0], f_accept};
    end
    always @* if (!f_pv) assume(reset);
    always @* if (f_pv) begin
        assert(busy == (|f_sh[EXEC_LATENCY-1:0]));                    // busy exactly for LATENCY cycles
        assert(result_enable == f_sh[EXEC_LATENCY]);                  // result exactly LATENCY+1 cycles after accept
        assert(can_accept == (!busy || f_sh[EXEC_LATENCY-1]));
        assert(!busy || (cycle_count >= ONE && cycle_count <= LAT));
    end
    always @(posedge clk) if (f_pv && !f_reset_q) begin
        // an instruction in flight is never overwritten
        if (f_busy_q && !f_last_q) assert(opcode_reg == f_opc_q && rob_tag_reg == f_tag_q && vj_reg == f_vj_q && vk_reg == f_vk_q);
    end
    always @(posedge clk) if (f_pv && f_reset_q) assert(!busy && !result_enable);
`endif

endmodule
