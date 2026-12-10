// rat_v2: arch register -> ROB tag map. Behaviour unchanged.
// Commit clears a mapping only if the tag still matches (an older commit
// cannot clear a newer mapping); a same-cycle rename of the same register
// wins because it is assigned last.
module rat_v2 (
    input  logic       clk,
    input  logic       reset,
    input  logic [4:0] src1_arch,
    output logic       src1_valid,
    output logic [2:0] src1_tag,
    input  logic [4:0] src2_arch,
    output logic       src2_valid,
    output logic [2:0] src2_tag,
    input  logic       rename_enable,
    input  logic [4:0] dest_arch,
    input  logic [2:0] dest_tag,
    input  logic       commit_enable,
    input  logic [4:0] commit_arch,
    input  logic [2:0] commit_tag
);
    logic [31:0] mapping_valid;          // packed: one reset-able vector
    logic [2:0]  mapping_tag [0:31];     // tags need no reset (gated by valid)

    assign src1_valid = mapping_valid[src1_arch];
    assign src1_tag   = mapping_tag[src1_arch];
    assign src2_valid = mapping_valid[src2_arch];
    assign src2_tag   = mapping_tag[src2_arch];

    always_ff @(posedge clk) begin
        if (reset) begin
            mapping_valid <= '0;
        end else begin
            if (commit_enable && mapping_valid[commit_arch] &&
                (mapping_tag[commit_arch] == commit_tag))
                mapping_valid[commit_arch] <= 1'b0;
            if (rename_enable)
                mapping_valid[dest_arch] <= 1'b1;   // rename wins
        end
    end

    always_ff @(posedge clk)
        if (!reset && rename_enable)
            mapping_tag[dest_arch] <= dest_tag;

`ifdef FORMAL
    reg f_pv = 1'b0, f_commit_q = 1'b0, f_rename_q = 1'b0, f_reset_q = 1'b0, f_ov_q;
    reg [4:0] f_ca_q, f_da_q; reg [2:0] f_ct_q, f_dt_q, f_ot_q;
    always @(posedge clk) begin
        f_pv <= 1'b1; f_reset_q <= reset; f_commit_q <= commit_enable; f_rename_q <= rename_enable;
        f_ca_q <= commit_arch; f_da_q <= dest_arch; f_ct_q <= commit_tag; f_dt_q <= dest_tag;
        f_ov_q <= mapping_valid[commit_arch]; f_ot_q <= mapping_tag[commit_arch];
    end
    always @* if (!f_pv) assume(reset);
    always @(posedge clk) if (f_pv) begin
        if (f_reset_q) assert(mapping_valid == 32'd0);
        else begin
            // an older (non-matching) commit can never clear a newer mapping
            if (f_commit_q && f_ov_q && f_ot_q != f_ct_q && !(f_rename_q && f_da_q == f_ca_q))
                assert(mapping_valid[f_ca_q] && mapping_tag[f_ca_q] == f_ot_q);
            // the matching commit clears it (unless renamed in the same cycle)
            if (f_commit_q && f_ov_q && f_ot_q == f_ct_q && !(f_rename_q && f_da_q == f_ca_q))
                assert(!mapping_valid[f_ca_q]);
            // rename always wins, also over a same-cycle commit of that register
            if (f_rename_q) assert(mapping_valid[f_da_q] && mapping_tag[f_da_q] == f_dt_q);
        end
    end
`endif

endmodule
