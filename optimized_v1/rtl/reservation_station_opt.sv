// reservation_station_opt: 4-entry RS, same ports as original.
// Changes vs original:
//  * Array + loop form replaces 4x hand-unrolled code (631 -> ~110 lines);
//    issue selection is computed ONCE (one-hot) and reused for release,
//    instead of re-evaluating the priority chain in the sequential block.
//  * dispatch_ready also counts the entry being issued this cycle, and
//    dispatch may reuse that slot (removes the 1-cycle stall when full).
//  * Fixed lowest-index issue priority and same-cycle CDB capture kept.
module reservation_station_opt #(
    parameter integer N = 4
) (
    input  logic        clk,
    input  logic        reset,
    input  logic        dispatch_enable,
    input  logic [2:0]  dispatch_opcode,
    input  logic [31:0] dispatch_vj,
    input  logic [31:0] dispatch_vk,
    input  logic        dispatch_qj_valid,
    input  logic [2:0]  dispatch_qj,
    input  logic        dispatch_qk_valid,
    input  logic [2:0]  dispatch_qk,
    input  logic [2:0]  dispatch_rob_tag,
    input  logic        cdb_enable,
    input  logic [2:0]  cdb_tag,
    input  logic [31:0] cdb_value,
    input  logic        issue_allow,
    output logic        dispatch_ready,
    output logic        issue_enable,
    output logic [2:0]  issue_opcode,
    output logic [31:0] issue_vj,
    output logic [31:0] issue_vk,
    output logic [2:0]  issue_rob_tag
);
    logic [N-1:0] busy, qj_valid, qk_valid;
    logic [2:0]   opcode  [0:N-1];
    logic [31:0]  vj      [0:N-1];
    logic [31:0]  vk      [0:N-1];
    logic [2:0]   qj      [0:N-1];
    logic [2:0]   qk      [0:N-1];
    logic [2:0]   rob_tag [0:N-1];

    logic [N-1:0] ready_vec, issue_sel, free_vec, alloc_sel;
    logic         found_i, found_a;

    assign ready_vec = busy & ~qj_valid & ~qk_valid;

    // One-hot priority selects (lowest index first).
    always_comb begin
        issue_sel = '0;
        alloc_sel = '0;
        found_i   = 1'b0;
        found_a   = 1'b0;
        for (int i = 0; i < N; i++) begin
            if (issue_allow && ready_vec[i] && !found_i) begin
                issue_sel[i] = 1'b1;
                found_i      = 1'b1;
            end
        end
        free_vec = ~busy | issue_sel;
        for (int i = 0; i < N; i++) begin
            if (free_vec[i] && !found_a) begin
                alloc_sel[i] = 1'b1;
                found_a      = 1'b1;
            end
        end
    end

    assign dispatch_ready = |free_vec;
    assign issue_enable   = |issue_sel;

    // One-hot AND-OR output mux.
    always_comb begin
        issue_opcode  = '0;
        issue_vj      = '0;
        issue_vk      = '0;
        issue_rob_tag = '0;
        for (int i = 0; i < N; i++) begin
            issue_opcode  |= {3{issue_sel[i]}}  & opcode[i];
            issue_vj      |= {32{issue_sel[i]}} & vj[i];
            issue_vk      |= {32{issue_sel[i]}} & vk[i];
            issue_rob_tag |= {3{issue_sel[i]}}  & rob_tag[i];
        end
    end

    wire cdb_hit_j = dispatch_qj_valid && cdb_enable && (dispatch_qj == cdb_tag);
    wire cdb_hit_k = dispatch_qk_valid && cdb_enable && (dispatch_qk == cdb_tag);

    always_ff @(posedge clk) begin
        if (reset) begin
            busy     <= '0;
            qj_valid <= '0;
            qk_valid <= '0;
        end else begin
            for (int i = 0; i < N; i++) begin
                // CDB wake-up of resident entries.
                if (cdb_enable && busy[i] && qj_valid[i] && (qj[i] == cdb_tag)) begin
                    vj[i]       <= cdb_value;
                    qj_valid[i] <= 1'b0;
                end
                if (cdb_enable && busy[i] && qk_valid[i] && (qk[i] == cdb_tag)) begin
                    vk[i]       <= cdb_value;
                    qk_valid[i] <= 1'b0;
                end
                // Release issued entry.
                if (issue_sel[i])
                    busy[i] <= 1'b0;
                // Dispatch (last: wins over release of a reused slot).
                if (dispatch_enable && alloc_sel[i]) begin
                    busy[i]     <= 1'b1;
                    opcode[i]   <= dispatch_opcode;
                    rob_tag[i]  <= dispatch_rob_tag;
                    qj[i]       <= dispatch_qj;
                    qk[i]       <= dispatch_qk;
                    vj[i]       <= cdb_hit_j ? cdb_value : dispatch_vj;
                    vk[i]       <= cdb_hit_k ? cdb_value : dispatch_vk;
                    qj_valid[i] <= dispatch_qj_valid && !cdb_hit_j;
                    qk_valid[i] <= dispatch_qk_valid && !cdb_hit_k;
                end
            end
        end
    end
endmodule
