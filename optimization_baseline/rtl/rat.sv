// ==============================================================
// Module : rat (Register Alias Table)
// Purpose: Maps each of the 32 registers to the ROB tag of the
//          newest instruction that will write it.
// Meaning: valid = 0 means read the Register File;
//          valid = 1 means the value belongs to that ROB entry.
// Ports  : two source lookups, one rename and one commit.
// ==============================================================
module rat (
    input  logic       clk,
    input  logic       reset,

    // Source register 1
    input  logic [4:0] src1_arch,
    output logic       src1_valid,
    output logic [2:0] src1_tag,

    // Source register 2
    input  logic [4:0] src2_arch,
    output logic       src2_valid,
    output logic [2:0] src2_tag,

    // Rename destination
    input  logic       rename_enable,
    input  logic [4:0] dest_arch,
    input  logic [2:0] dest_tag,

    // Commit information
    input  logic       commit_enable,
    input  logic [4:0] commit_arch,
    input  logic [2:0] commit_tag
);

    // One mapping (valid bit and 3-bit ROB tag) per register.
    logic       mapping_valid [0:31];
    logic [2:0] mapping_tag   [0:31];

    // Loop index used during reset.
    integer i;

    // Combinational lookup
    always_comb begin

        // Return the current mapping of each source register.
        src1_valid = mapping_valid[src1_arch];
        src1_tag   = mapping_tag[src1_arch];

        src2_valid = mapping_valid[src2_arch];
        src2_tag   = mapping_tag[src2_arch];

    end

    // Rename and commit updates
    always_ff @(posedge clk) begin

        // Reset: no register has a pending producer.
        if (reset) begin

            for (i = 0; i < 32; i = i + 1) begin
                mapping_valid[i] <= 1'b0;
                mapping_tag[i]   <= 3'b000;
            end

        end
        else begin

            // Remove the mapping when its producer commits.
            // Only clear it if the mapping still belongs
            // to that exact ROB entry.
            // Must execute BEFORE rename to ensure rename takes
            // priority when both target the same architectural register.
            if (commit_enable) begin

                if (mapping_valid[commit_arch] &&
                    (mapping_tag[commit_arch] == commit_tag)) begin

                    mapping_valid[commit_arch] <= 1'b0;
                    mapping_tag[commit_arch]   <= 3'b000;

                end

            end

            // New instruction becomes the producer
            // of the destination register.
            // If dest_arch == commit_arch (same register being renamed
            // and committed simultaneously), this rename takes
            // priority and overwrites the commit clearing.
            if (rename_enable) begin
                mapping_valid[dest_arch] <= 1'b1;
                mapping_tag[dest_arch]   <= dest_tag;
            end

        end

    end

endmodule