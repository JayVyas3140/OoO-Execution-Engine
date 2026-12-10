// ooo_core_v2: top level.
// Ports vs original: + commit_* outputs (observability/synthesis), and an
// explicit register-initialization port (init_*). The ISA has register-only
// operands, so from an all-zero reset state no instruction can create a
// non-zero value; init_* is the architectural way to load initial registers.
//   * init_valid is held with init_addr/init_data until init_ready.
//   * init_ready = ROB empty (core fully drained, no commit/dispatch hazard).
//   * While init_valid is high instr_ready is low (drain, then write, then resume).
//   * Writes to R0 are ignored. After reset every register reads 0.
module ooo_core_v2 #(
    parameter integer AGE_ORDER = 1
) (
    input  logic        clk,
    input  logic        reset,
    input  logic        instr_valid,
    output logic        instr_ready,
    input  logic [2:0]  instr_opcode,
    input  logic [4:0]  instr_src1,
    input  logic [4:0]  instr_src2,
    input  logic [4:0]  instr_dest,
    output logic        commit_valid,
    output logic [4:0]  commit_dest,
    output logic [31:0] commit_value,
    output logic [2:0]  commit_tag,
    input  logic        init_valid,
    output logic        init_ready,
    input  logic [4:0]  init_addr,
    input  logic [31:0] init_data
);
    logic        rob_allocate_valid, rob_full, rob_empty, rs_dispatch_ready;
    logic [2:0]  rob_allocate_tag;
    logic        rob_commit_enable;
    logic [4:0]  rob_commit_dest;
    logic [31:0] rob_commit_value;
    logic [2:0]  rob_commit_tag;
    logic        rat_src1_valid, rat_src2_valid;
    logic [2:0]  rat_src1_tag, rat_src2_tag;
    logic        rob_src1_ready, rob_src2_ready;
    logic [31:0] rob_src1_value, rob_src2_value;
    logic [31:0] rf_src1_data, rf_src2_data;
    logic [31:0] rs_dispatch_vj, rs_dispatch_vk;
    logic        rs_dispatch_qj_valid, rs_dispatch_qk_valid;
    logic [2:0]  rs_dispatch_qj, rs_dispatch_qk;
    logic        rs_issue_enable;
    logic [2:0]  rs_issue_opcode, rs_issue_rob_tag;
    logic [31:0] rs_issue_vj, rs_issue_vk;
    logic        issue_enable;
    logic [2:0]  issue_opcode, issue_rob_tag;
    logic [31:0] issue_vj, issue_vk;
    logic        execution_busy, execution_can_accept;
    logic        execution_result_enable;
    logic [31:0] execution_result;
    logic [2:0]  execution_result_tag;
    logic        init_fire, rf_we;
    logic [4:0]  rf_wa;
    logic [31:0] rf_wd;

    assign commit_valid = rob_commit_enable;
    assign commit_dest  = rob_commit_dest;
    assign commit_value = rob_commit_value;
    assign commit_tag   = rob_commit_tag;

    // Init and commit are mutually exclusive: init_fire requires an empty ROB.
    assign init_ready = rob_empty && !reset;
    assign init_fire  = init_valid && init_ready;
    assign rf_we = rob_commit_enable | init_fire;
    assign rf_wa = rob_commit_enable ? rob_commit_dest  : init_addr;
    assign rf_wd = rob_commit_enable ? rob_commit_value : init_data;

    register_file_v2 rf (
        .clk(clk), .reset(reset),
        .read_addr1(instr_src1), .read_addr2(instr_src2),
        .read_data1(rf_src1_data), .read_data2(rf_src2_data),
        .write_enable(rf_we), .write_addr(rf_wa), .write_data(rf_wd)
    );

    rat_v2 rat_unit (
        .clk(clk), .reset(reset),
        .src1_arch(instr_src1), .src1_valid(rat_src1_valid), .src1_tag(rat_src1_tag),
        .src2_arch(instr_src2), .src2_valid(rat_src2_valid), .src2_tag(rat_src2_tag),
        .rename_enable(rob_allocate_valid && (instr_dest != 5'd0)),
        .dest_arch(instr_dest), .dest_tag(rob_allocate_tag),
        .commit_enable(rob_commit_enable), .commit_arch(rob_commit_dest),
        .commit_tag(rob_commit_tag)
    );

    reorder_buffer_v2 rob (
        .clk(clk), .reset(reset),
        .allocate_enable(instr_valid && instr_ready), .allocate_dest(instr_dest),
        .allocate_valid(rob_allocate_valid), .allocate_tag(rob_allocate_tag),
        .result_enable(execution_result_enable), .result_tag(execution_result_tag),
        .result_value(execution_result),
        .commit_enable(rob_commit_enable), .commit_dest(rob_commit_dest),
        .commit_value(rob_commit_value), .commit_tag(rob_commit_tag),
        .full(rob_full), .empty(rob_empty),
        .src1_tag_in(rat_src1_tag), .src1_ready_out(rob_src1_ready), .src1_value_out(rob_src1_value),
        .src2_tag_in(rat_src2_tag), .src2_ready_out(rob_src2_ready), .src2_value_out(rob_src2_value)
    );

    // Operand source: completed ROB entry (incl. same-cycle CDB), else pending
    // tag, else architectural register file.
    always_comb begin
        rs_dispatch_qj_valid = rat_src1_valid && !rob_src1_ready;
        rs_dispatch_qj       = rat_src1_tag;
        rs_dispatch_vj       = !rat_src1_valid ? rf_src1_data :
                               rob_src1_ready  ? rob_src1_value : 32'd0;
        rs_dispatch_qk_valid = rat_src2_valid && !rob_src2_ready;
        rs_dispatch_qk       = rat_src2_tag;
        rs_dispatch_vk       = !rat_src2_valid ? rf_src2_data :
                               rob_src2_ready  ? rob_src2_value : 32'd0;
    end

    // No acceptance during reset (reset would silently drop it) or init drain.
    assign instr_ready = rs_dispatch_ready && (!rob_full || rob_commit_enable)
                         && !reset && !init_valid;

    reservation_station_v2 #(.AGE_ORDER(AGE_ORDER)) rs (
        .clk(clk), .reset(reset),
        .dispatch_enable(rob_allocate_valid), .dispatch_opcode(instr_opcode),
        .dispatch_vj(rs_dispatch_vj), .dispatch_vk(rs_dispatch_vk),
        .dispatch_qj_valid(rs_dispatch_qj_valid), .dispatch_qj(rs_dispatch_qj),
        .dispatch_qk_valid(rs_dispatch_qk_valid), .dispatch_qk(rs_dispatch_qk),
        .dispatch_rob_tag(rob_allocate_tag),
        .cdb_enable(execution_result_enable), .cdb_tag(execution_result_tag),
        .cdb_value(execution_result),
        .issue_allow(execution_can_accept),
        .dispatch_ready(rs_dispatch_ready),
        .issue_enable(rs_issue_enable), .issue_opcode(rs_issue_opcode),
        .issue_vj(rs_issue_vj), .issue_vk(rs_issue_vk), .issue_rob_tag(rs_issue_rob_tag)
    );

    issue_unit_v2 issue (
        .rs_issue_enable(rs_issue_enable), .rs_opcode(rs_issue_opcode),
        .rs_vj(rs_issue_vj), .rs_vk(rs_issue_vk), .rs_rob_tag(rs_issue_rob_tag),
        .issue_enable(issue_enable), .issue_opcode(issue_opcode),
        .issue_vj(issue_vj), .issue_vk(issue_vk), .issue_rob_tag(issue_rob_tag)
    );

    execution_unit_v2 #(.EXEC_LATENCY(3)) execution (
        .clk(clk), .reset(reset),
        .issue_enable(issue_enable), .issue_opcode(issue_opcode),
        .issue_vj(issue_vj), .issue_vk(issue_vk), .issue_rob_tag(issue_rob_tag),
        .busy(execution_busy), .can_accept(execution_can_accept),
        .result_enable(execution_result_enable), .result(execution_result),
        .result_tag(execution_result_tag)
    );

`ifdef FORMAL
    reg f_pv = 1'b0, f_reset_q = 1'b0;
    always @(posedge clk) begin f_pv <= 1'b1; f_reset_q <= reset; end
    always @* if (!f_pv) assume(reset);
    always @* if (f_pv) begin
        assert(!(instr_valid && instr_ready) || (rob_allocate_valid && rs_dispatch_ready));   // accepted => allocated in ROB and RS (no loss)
        assert(!(init_fire && rob_commit_enable));                                           // init and commit never collide
        assert(!(rob_allocate_valid && !instr_valid));
        assert(!reset || !instr_ready);
        assert(!rob_commit_enable || !rob_empty);
    end
    always @(posedge clk) if (f_pv && f_reset_q) assert(rob_empty && !execution_busy && !execution_result_enable && !commit_valid);
`endif

endmodule
