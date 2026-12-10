// register_file_opt: 32 x 32-bit, 2 async reads, 1 sync write, R0 = 0.
// Unchanged behaviour. No reset (kept: a 1024-bit reset costs area and the
// core never reads an unwritten register except in test preload). No
// write-through bypass is needed: the core forwards same-cycle commits
// from the ROB (see ooo_core_opt operand selection).
module register_file_opt (
    input  logic        clk,
    input  logic [4:0]  read_addr1,
    input  logic [4:0]  read_addr2,
    output logic [31:0] read_data1,
    output logic [31:0] read_data2,
    input  logic        write_enable,
    input  logic [4:0]  write_addr,
    input  logic [31:0] write_data
);
    logic [31:0] registers [0:31];

    assign read_data1 = (read_addr1 == 5'd0) ? 32'd0 : registers[read_addr1];
    assign read_data2 = (read_addr2 == 5'd0) ? 32'd0 : registers[read_addr2];

    always_ff @(posedge clk)
        if (write_enable && (write_addr != 5'd0))
            registers[write_addr] <= write_data;
endmodule
