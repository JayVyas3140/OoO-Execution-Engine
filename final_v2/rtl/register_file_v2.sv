// register_file_v2: 32 x 32, two async reads, one sync write, R0 hardwired 0.
// Initialization: the 1024 data flops have NO reset. A 32-bit 'written' vector
// (cleared by reset) masks reads of never-written registers to 0, so after
// reset every architectural register reads 0 (defined state) at a cost of
// 32 flops instead of 1024 resettable flops. Reset has priority over a
// same-cycle write (no pre-reset commit becomes visible).
module register_file_v2 (
    input  logic        clk,
    input  logic        reset,
    input  logic [4:0]  read_addr1,
    input  logic [4:0]  read_addr2,
    output logic [31:0] read_data1,
    output logic [31:0] read_data2,
    input  logic        write_enable,
    input  logic [4:0]  write_addr,
    input  logic [31:0] write_data
);
    logic [31:0] registers [0:31];
    logic [31:0] written;

    assign read_data1 = (read_addr1 == 5'd0 || !written[read_addr1]) ? 32'd0 : registers[read_addr1];
    assign read_data2 = (read_addr2 == 5'd0 || !written[read_addr2]) ? 32'd0 : registers[read_addr2];

    always_ff @(posedge clk) begin
        if (write_enable && (write_addr != 5'd0))
            registers[write_addr] <= write_data;
        if (reset)
            written <= 32'd0;
        else if (write_enable && (write_addr != 5'd0))
            written[write_addr] <= 1'b1;
    end

`ifdef FORMAL
    reg f_pv = 1'b0, f_reset_q = 1'b0;
    always @(posedge clk) begin f_pv <= 1'b1; f_reset_q <= reset; end
    always @* if (!f_pv) assume(reset);
    always @* if (f_pv) begin
        assert(read_addr1 != 5'd0 || read_data1 == 32'd0);            // R0 hardwired zero
        assert(read_addr2 != 5'd0 || read_data2 == 32'd0);
        if (f_reset_q) assert(read_data1 == 32'd0 && read_data2 == 32'd0);   // defined state after reset
    end
`endif

endmodule
