// rat_opt: arch register -> ROB tag map. Behaviour unchanged.
// Commit clears a mapping only if the tag still matches (an older commit
// cannot clear a newer mapping); a same-cycle rename of the same register
// wins because it is assigned last.
module rat_opt (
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
endmodule
