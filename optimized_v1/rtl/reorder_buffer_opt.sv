// reorder_buffer_opt: 8-entry circular ROB, same ports as original.
// Changes vs original:
//  * 4-bit head/tail pointers with wrap bit replace the separate 4-bit
//    occupancy counter and its inc/dec adder (full/empty from compare).
//  * Allocation is allowed when full if the head commits this cycle
//    (slot reuse). The allocate block is placed after commit so the new
//    entry's busy/ready win when tail == head.
//  * Redundant clear of value[] on allocate removed (gated by ready).
module reorder_buffer_opt (
    input  logic        clk,
    input  logic        reset,
    input  logic        allocate_enable,
    input  logic [4:0]  allocate_dest,
    output logic        allocate_valid,
    output logic [2:0]  allocate_tag,
    input  logic        result_enable,
    input  logic [2:0]  result_tag,
    input  logic [31:0] result_value,
    output logic        commit_enable,
    output logic [4:0]  commit_dest,
    output logic [31:0] commit_value,
    output logic [2:0]  commit_tag,
    output logic        full,
    output logic        empty,
    input  logic [2:0]  src1_tag_in,
    output logic        src1_ready_out,
    output logic [31:0] src1_value_out,
    input  logic [2:0]  src2_tag_in,
    output logic        src2_ready_out,
    output logic [31:0] src2_value_out
);
    logic [7:0]  busy, ready;
    logic [4:0]  dest  [0:7];
    logic [31:0] value [0:7];
    logic [3:0]  head, tail;      // [3] = wrap bit

    assign empty = (head == tail);
    assign full  = (head[2:0] == tail[2:0]) && (head[3] != tail[3]);

    // Operand lookup with same-cycle CDB bypass.
    always_comb begin
        src1_ready_out = busy[src1_tag_in] && ready[src1_tag_in];
        src1_value_out = value[src1_tag_in];
        src2_ready_out = busy[src2_tag_in] && ready[src2_tag_in];
        src2_value_out = value[src2_tag_in];
        if (result_enable && (result_tag == src1_tag_in)) begin
            src1_ready_out = 1'b1;
            src1_value_out = result_value;
        end
        if (result_enable && (result_tag == src2_tag_in)) begin
            src2_ready_out = 1'b1;
            src2_value_out = result_value;
        end
    end

    assign commit_tag     = head[2:0];
    assign commit_enable  = busy[head[2:0]] && ready[head[2:0]];
    assign commit_dest    = commit_enable ? dest[head[2:0]]  : 5'd0;
    assign commit_value   = commit_enable ? value[head[2:0]] : 32'd0;

    assign allocate_tag   = tail[2:0];
    assign allocate_valid = allocate_enable && (!full || commit_enable);

    always_ff @(posedge clk) begin
        if (reset) begin
            head  <= '0;
            tail  <= '0;
            busy  <= '0;
            ready <= '0;
        end else begin
            if (result_enable) begin
                value[result_tag] <= result_value;
                ready[result_tag] <= 1'b1;
            end
            if (commit_enable) begin
                busy[head[2:0]]  <= 1'b0;
                ready[head[2:0]] <= 1'b0;
                head <= head + 4'd1;
            end
            if (allocate_valid) begin
                busy[tail[2:0]]  <= 1'b1;
                ready[tail[2:0]] <= 1'b0;
                dest[tail[2:0]]  <= allocate_dest;
                tail <= tail + 4'd1;
            end
        end
    end
endmodule
