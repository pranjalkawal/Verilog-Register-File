`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Enhanced parameterized register file
// Based on the original registerfile architecture:
//   - one synchronous write port
//   - two asynchronous read ports
// Added:
//   - byte-enable writes
//   - write-through/read-after-write forwarding on both read ports
//   - hardwired register zero
//
// Notes:
//   * Active-high, synchronous reset is preserved from the original design.
//   * DATA_WIDTH must be a positive multiple of 8.
//   * Invalid addresses (>= NUM_REG) read as zero and are ignored on writes.
//   * Forwarding is active while writeenable is asserted, before the clock edge.
//     For partial writes, forwarded data is merged with the old register value.
//////////////////////////////////////////////////////////////////////////////////

module registerfile #(
    parameter data_width = 32,
    parameter num_reg    = 32,
    parameter addr_width = 5,
    parameter BYTE_LANES = data_width / 8
) (
    input                       writeenable,
    input                       clk,
    input                       reset,

    input      [BYTE_LANES-1:0] byte_enable,
    input      [addr_width-1:0] read_address1,
    input      [addr_width-1:0] read_address2,
    input      [addr_width-1:0] write_address,
    input      [data_width-1:0] write_data,

    output     [data_width-1:0] read_data1,
    output     [data_width-1:0] read_data2
);

    reg [data_width-1:0] reg_file [0:num_reg-1];

    integer i;
    integer lane;

    wire write_address_valid;
    wire read_address1_valid;
    wire read_address2_valid;

    assign write_address_valid = (write_address < num_reg);
    assign read_address1_valid = (read_address1 < num_reg);
    assign read_address2_valid = (read_address2 < num_reg);

    // Merge enabled bytes from write_data with disabled bytes from old data.
    reg [data_width-1:0] forwarded_write_data;

    always @* begin
        forwarded_write_data = 0;
        if (write_address_valid && (write_address != 0))
            forwarded_write_data = reg_file[write_address];

        for (lane = 0; lane < BYTE_LANES; lane = lane + 1) begin
            if (byte_enable[lane])
                forwarded_write_data[lane*8 +: 8] = write_data[lane*8 +: 8];
        end
    end

    // Original synchronous reset and synchronous write behaviour retained.
    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < num_reg; i = i + 1)
                reg_file[i] <= {data_width{1'b0}};
        end
        else if (writeenable && write_address_valid && (write_address != 0)) begin
            for (i = 0; i < BYTE_LANES; i = i + 1) begin
                if (byte_enable[i])
                    reg_file[write_address][i*8 +: 8] <= write_data[i*8 +: 8];
            end
        end
    end

    // Asynchronous read ports with write-through forwarding.
    // Register zero is hardwired to zero at the read interface.
    assign read_data1 =
        (read_address1 == 0) ? {data_width{1'b0}} :
        (!read_address1_valid) ? {data_width{1'b0}} :
        (writeenable && !reset && write_address_valid &&
         (write_address != 0) && (write_address == read_address1)) ?
            forwarded_write_data : reg_file[read_address1];

    assign read_data2 =
        (read_address2 == 0) ? {data_width{1'b0}} :
        (!read_address2_valid) ? {data_width{1'b0}} :
        (writeenable && !reset && write_address_valid &&
         (write_address != 0) && (write_address == read_address2)) ?
            forwarded_write_data : reg_file[read_address2];

endmodule
