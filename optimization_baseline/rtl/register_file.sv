// ==============================================================
// Module : register_file
// Purpose: Architectural register storage, 32 registers x 32 bits.
// Ports  : two combinational reads and one clocked write.
// Note   : register 0 always reads as zero. There is no reset.
// ==============================================================
module register_file (
    input  logic        clk,

    input  logic [4:0]  read_addr1,
    input  logic [4:0]  read_addr2,
    output logic [31:0] read_data1,
    output logic [31:0] read_data2,

    input  logic        write_enable,
    input  logic [4:0]  write_addr,
    input  logic [31:0] write_data
);

    // Register storage array.
    logic [31:0] registers [0:31];

    // Combinational read ports.
    // Register 0 is permanently zero.
    always_comb begin

        // Read port 1.
        if (read_addr1 == 5'd0)
            read_data1 = 32'd0;
        else
            read_data1 = registers[read_addr1];

        // Read port 2.
        if (read_addr2 == 5'd0)
            read_data2 = 32'd0;
        else
            read_data2 = registers[read_addr2];

    end

    // Synchronous write port.
    // Writes to register 0 are ignored.
    always_ff @(posedge clk) begin

        // Store the value on the rising clock edge when writing is enabled.
        if (write_enable && (write_addr != 5'd0))
            registers[write_addr] <= write_data;

    end

endmodule