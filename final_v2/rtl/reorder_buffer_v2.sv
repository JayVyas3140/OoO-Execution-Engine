// reorder_buffer_v2: 8-entry circular ROB, same ports as original.
// Changes vs original:
//  * 4-bit head/tail pointers with wrap bit replace the separate 4-bit
//    occupancy counter and its inc/dec adder (full/empty from compare).
//  * Allocation is allowed when full if the head commits this cycle
//    (slot reuse). The allocate block is placed after commit so the new
//    entry's busy/ready win when tail == head.
//  * v2: commit_dest/commit_value no longer gated by commit_enable (valid only
//    with commit_enable; saves 37 AND gates).
//  * Redundant clear of value[] on allocate removed (gated by ready).
module reorder_buffer_v2 (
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
    assign commit_dest    = dest[head[2:0]];      // valid only when commit_enable
    assign commit_value   = value[head[2:0]];     // valid only when commit_enable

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

`ifdef FORMAL
    // ---- formal properties (Yosys; compile with -D FORMAL) ----
    reg f_pv = 1'b0, f_alloc_q = 1'b0, f_commit_q = 1'b0, f_reset_q = 1'b0;
    reg [3:0] f_occ_q, f_head_q, f_tail_q;
    wire [3:0] f_occ = tail - head;
    always @(posedge clk) begin
        f_pv <= 1'b1; f_alloc_q <= allocate_valid; f_commit_q <= commit_enable; f_reset_q <= reset;
        f_occ_q <= f_occ; f_head_q <= head; f_tail_q <= tail;
    end
    always @* if (!f_pv) assume(reset);
`ifdef FORMAL_CORE
    always @* if (f_pv && result_enable) assert(busy[result_tag] && !ready[result_tag]);   // proven for the core
`else
    always @* if (f_pv && result_enable) assume(busy[result_tag] && !ready[result_tag]);   // environment
`endif
    function [3:0] f_pop(input [7:0] v); integer k; begin f_pop = 4'd0; for (k = 0; k < 8; k = k + 1) f_pop = f_pop + v[k]; end endfunction
    always @* if (f_pv) begin
        assert(f_occ <= 4'd8);                                   // occupancy never exceeds capacity
        assert(!commit_enable || (!empty && busy[head[2:0]] && ready[head[2:0]]));   // invalid entries cannot retire
        assert(!allocate_valid || !full || commit_enable);       // no allocation into a full ROB
        assert(!(full && empty));
        assert(f_pop(busy) == f_occ);
        assert((ready & ~busy) == 8'd0);
    end
    genvar f_i;
    generate for (f_i = 0; f_i < 8; f_i = f_i + 1) begin : f_contig
        localparam [2:0] GI = f_i;
        wire [2:0] f_d = GI - head[2:0];
        always @* if (f_pv) assert(busy[f_i] == ({1'b0, f_d} < f_occ));   // busy entries are exactly head..tail-1
    end endgenerate
    always @(posedge clk) if (f_pv) begin
        if (f_reset_q) assert(empty && busy == 8'd0 && ready == 8'd0);      // reset invalidates everything
        else begin
            assert(f_occ == f_occ_q + f_alloc_q - f_commit_q);              // incl. full alloc+retire: occupancy preserved
            assert(head == f_head_q + f_commit_q);                          // in-order, one retirement at a time
            assert(tail == f_tail_q + f_alloc_q);
            if (f_commit_q && !(f_alloc_q && f_tail_q[2:0] == f_head_q[2:0])) assert(!busy[f_head_q[2:0]]);  // retired once
        end
    end
`endif

endmodule
