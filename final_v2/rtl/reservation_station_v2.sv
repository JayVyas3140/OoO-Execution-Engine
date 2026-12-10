// reservation_station_v2: 4-entry RS, ports as original.
// AGE_ORDER=1 (default): oldest-ready-first via a 4x4 age matrix
//   older[j][i]=1 -> entry j was allocated before entry i. A newly allocated
//   entry is the youngest. Removes lowest-index-first starvation (see
//   REPORT: an old ready op in a high index could be bypassed by every newer
//   op allocated into a lower index; bounded only by ROB capacity).
// AGE_ORDER=0: original fixed lowest-index priority (kept for comparison).
// Also: dispatch may reuse the entry issuing this cycle; same-cycle CDB capture.
module reservation_station_v2 #(
    parameter integer N = 4,
    parameter integer AGE_ORDER = 1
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
    logic [N-1:0] older   [0:N-1];       // older[j][i]: j older than i

    logic [N-1:0] ready_vec, issue_sel, free_vec, alloc_sel;
    logic         found_i, found_a;
    integer       si, sj, ai, mi, fi, fj, gi, gj;   // one loop index set per block

    assign ready_vec = busy & ~qj_valid & ~qk_valid;

    // ---------------- issue select ----------------
    always_comb begin
        issue_sel = {N{1'b0}};
        found_i   = 1'b0;
        for (si = 0; si < N; si = si + 1) begin
            if (AGE_ORDER != 0) begin
                // selected if ready and no READY entry is older than it
                issue_sel[si] = issue_allow && ready_vec[si];
                for (sj = 0; sj < N; sj = sj + 1)
                    if (sj != si && ready_vec[sj] && older[sj][si])
                        issue_sel[si] = 1'b0;
            end else begin
                if (issue_allow && ready_vec[si] && !found_i) begin
                    issue_sel[si] = 1'b1;
                    found_i      = 1'b1;
                end
            end
        end
    end

    // ---------------- allocate select (lowest free) ----------------
    always_comb begin
        free_vec  = ~busy | issue_sel;
        alloc_sel = {N{1'b0}};
        found_a   = 1'b0;
        for (ai = 0; ai < N; ai = ai + 1)
            if (free_vec[ai] && !found_a) begin
                alloc_sel[ai] = 1'b1;
                found_a       = 1'b1;
            end
    end

    assign dispatch_ready = |free_vec;
    assign issue_enable   = |issue_sel;

    always_comb begin
        issue_opcode  = 3'd0;
        issue_vj      = 32'd0;
        issue_vk      = 32'd0;
        issue_rob_tag = 3'd0;
        for (mi = 0; mi < N; mi = mi + 1) begin
            issue_opcode  = issue_opcode  | ({3{issue_sel[mi]}}  & opcode[mi]);
            issue_vj      = issue_vj      | ({32{issue_sel[mi]}} & vj[mi]);
            issue_vk      = issue_vk      | ({32{issue_sel[mi]}} & vk[mi]);
            issue_rob_tag = issue_rob_tag | ({3{issue_sel[mi]}}  & rob_tag[mi]);
        end
    end

    wire cdb_hit_j = dispatch_qj_valid && cdb_enable && (dispatch_qj == cdb_tag);
    wire cdb_hit_k = dispatch_qk_valid && cdb_enable && (dispatch_qk == cdb_tag);

    always_ff @(posedge clk) begin
        if (reset) begin
            busy     <= {N{1'b0}};
            qj_valid <= {N{1'b0}};
            qk_valid <= {N{1'b0}};
        end else begin
            for (fi = 0; fi < N; fi = fi + 1) begin
                if (cdb_enable && busy[fi] && qj_valid[fi] && (qj[fi] == cdb_tag)) begin
                    vj[fi]       <= cdb_value;
                    qj_valid[fi] <= 1'b0;
                end
                if (cdb_enable && busy[fi] && qk_valid[fi] && (qk[fi] == cdb_tag)) begin
                    vk[fi]       <= cdb_value;
                    qk_valid[fi] <= 1'b0;
                end
                if (issue_sel[fi])
                    busy[fi] <= 1'b0;
                if (dispatch_enable && alloc_sel[fi]) begin
                    busy[fi]     <= 1'b1;
                    opcode[fi]   <= dispatch_opcode;
                    rob_tag[fi]  <= dispatch_rob_tag;
                    qj[fi]       <= dispatch_qj;
                    qk[fi]       <= dispatch_qk;
                    vj[fi]       <= cdb_hit_j ? cdb_value : dispatch_vj;
                    vk[fi]       <= cdb_hit_k ? cdb_value : dispatch_vk;
                    qj_valid[fi] <= dispatch_qj_valid && !cdb_hit_j;
                    qk_valid[fi] <= dispatch_qk_valid && !cdb_hit_k;
                end
            end
        end
    end

    // Age matrix: new entry becomes youngest. Not reset (only meaningful
    // between busy entries; a new allocation rewrites its row and column).
    always_ff @(posedge clk) begin
        if (AGE_ORDER != 0 && dispatch_enable) begin
            for (gi = 0; gi < N; gi = gi + 1)
                if (alloc_sel[gi])
                    for (gj = 0; gj < N; gj = gj + 1) begin
                        older[gi][gj] <= 1'b0;          // i is older than nobody
                        if (gj != gi) older[gj][gi] <= 1'b1;  // everyone else older than i
                    end
        end
    end

`ifdef FORMAL
    reg f_pv = 1'b0, f_reset_q = 1'b0;
    always @(posedge clk) begin f_pv <= 1'b1; f_reset_q <= reset; end
    always @* if (!f_pv) assume(reset);
`ifdef FORMAL_CORE
    always @* if (f_pv && dispatch_enable) assert(dispatch_ready);
`else
    always @* if (f_pv && dispatch_enable) assume(dispatch_ready);   // core dispatches only when ready
`endif
    integer fa, fb, fc;
    always @* if (f_pv) begin
        assert(!issue_enable || issue_allow);                         // issue only when allowed
        assert((issue_sel & ~ready_vec) == {N{1'b0}});                // never issue unresolved operands
        assert((issue_sel & (issue_sel - 1'b1)) == {N{1'b0}});        // at most one entry per cycle
        assert(!(issue_allow && (|ready_vec)) || issue_enable);       // a ready entry is never left idle
        assert((alloc_sel & (alloc_sel - 1'b1)) == {N{1'b0}});
        assert((alloc_sel & ~free_vec) == {N{1'b0}});
        assert(!(|free_vec) || (|alloc_sel));
        assert(dispatch_ready == (|free_vec));
        if (AGE_ORDER != 0) begin
            for (fa = 0; fa < N; fa = fa + 1) for (fb = 0; fb < N; fb = fb + 1) if (fa != fb) begin
                assert(!(issue_sel[fa] && ready_vec[fb] && older[fb][fa]));            // oldest-ready-first
                if (fa < fb) assert(!(busy[fa] && busy[fb]) || (older[fa][fb] ^ older[fb][fa]));  // total order
                for (fc = 0; fc < N; fc = fc + 1) if (fc != fa && fc != fb)
                    assert(!(busy[fa] && busy[fb] && busy[fc] && older[fa][fb] && older[fb][fc]) || older[fa][fc]); // transitive
            end
        end
    end
    always @(posedge clk) if (f_pv && f_reset_q) assert(busy == {N{1'b0}});
`endif

endmodule
