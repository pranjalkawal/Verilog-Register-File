`timescale 1ns / 1ps

module registerfile_tb;

    parameter DATA_WIDTH = 32;
    parameter NUM_REG    = 32;
    parameter ADDR_WIDTH = 5;
    parameter BYTE_LANES = DATA_WIDTH / 8;

    reg clk;
    reg reset;
    reg writeenable;
    reg [BYTE_LANES-1:0] byte_enable;
    reg [ADDR_WIDTH-1:0] read_address1, read_address2, write_address;
    reg [DATA_WIDTH-1:0] write_data;

    wire [DATA_WIDTH-1:0] read_data1, read_data2;

    reg [DATA_WIDTH-1:0] expected_mem [0:NUM_REG-1];

    integer errors;
    integer tests;
    integer i, j;
    integer seed;
    reg [DATA_WIDTH-1:0] merged;
    reg [DATA_WIDTH-1:0] random_data;
    reg [BYTE_LANES-1:0] random_be;

    registerfile #(
        .data_width(DATA_WIDTH),
        .num_reg(NUM_REG),
        .addr_width(ADDR_WIDTH),
        .BYTE_LANES(BYTE_LANES)
    ) dut (
        .writeenable(writeenable),
        .clk(clk),
        .reset(reset),
        .byte_enable(byte_enable),
        .read_address1(read_address1),
        .read_address2(read_address2),
        .write_address(write_address),
        .write_data(write_data),
        .read_data1(read_data1),
        .read_data2(read_data2)
    );

    always #5 clk = ~clk;

    task check_value;
        input [DATA_WIDTH-1:0] actual;
        input [DATA_WIDTH-1:0] expected;
        input [8*40-1:0] label;
        begin
            tests = tests + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL @%0t: %0s actual=0x%h expected=0x%h",
                         $time, label, actual, expected);
            end
            else begin
                $display("PASS @%0t: %0s = 0x%h", $time, label, actual);
            end
        end
    endtask

    task check_reads;
        input [ADDR_WIDTH-1:0] addr_a;
        input [ADDR_WIDTH-1:0] addr_b;
        begin
            read_address1 = addr_a;
            read_address2 = addr_b;
            #1;
            if (addr_a < NUM_REG)
                check_value(read_data1, expected_mem[addr_a], "read port 1");
            else
                check_value(read_data1, {DATA_WIDTH{1'b0}}, "invalid read port 1");

            if (addr_b < NUM_REG)
                check_value(read_data2, expected_mem[addr_b], "read port 2");
            else
                check_value(read_data2, {DATA_WIDTH{1'b0}}, "invalid read port 2");
        end
    endtask

    // Drives a write on a falling edge, checks forwarding before the rising
    // edge, updates the reference model at the rising edge, then checks storage.
    task do_write;
        input [ADDR_WIDTH-1:0] addr;
        input [DATA_WIDTH-1:0] data;
        input [BYTE_LANES-1:0] be;
        input enable;
        integer b;
        begin
            @(negedge clk);
            write_address = addr;
            write_data = data;
            byte_enable = be;
            writeenable = enable;
            read_address1 = addr;
            read_address2 = addr;
            #1;

            merged = (addr < NUM_REG) ? expected_mem[addr] : {DATA_WIDTH{1'b0}};
            for (b = 0; b < BYTE_LANES; b = b + 1)
                if (be[b])
                    merged[b*8 +: 8] = data[b*8 +: 8];

            // Forwarding is expected only for a legal, enabled, nonzero write.
            if (enable && (addr != 0) && (addr < NUM_REG)) begin
                check_value(read_data1, merged, "pre-clock forwarding port 1");
                check_value(read_data2, merged, "pre-clock forwarding port 2");
            end

            @(posedge clk);
            if (reset) begin
                for (b = 0; b < NUM_REG; b = b + 1)
                    expected_mem[b] = {DATA_WIDTH{1'b0}};
            end
            else if (enable && (addr != 0) && (addr < NUM_REG)) begin
                for (b = 0; b < BYTE_LANES; b = b + 1)
                    if (be[b])
                        expected_mem[addr][b*8 +: 8] = data[b*8 +: 8];
            end
            #1;
            if (addr < NUM_REG)
                check_value(read_data1, expected_mem[addr], "post-clock stored value");

            @(negedge clk);
            writeenable = 0;
            byte_enable = {BYTE_LANES{1'b0}};
            #1;
        end
    endtask

    initial begin
        clk = 0;
        reset = 0;
        writeenable = 0;
        byte_enable = 0;
        write_address = 0;
        write_data = 0;
        read_address1 = 0;
        read_address2 = 0;
        errors = 0;
        tests = 0;
        seed = 32'h13579BDF;

        for (i = 0; i < NUM_REG; i = i + 1)
            expected_mem[i] = {DATA_WIDTH{1'b0}};

        // Synchronous active-high reset.
        @(negedge clk);
        reset = 1;
        @(posedge clk);
        #1;
        for (i = 0; i < NUM_REG; i = i + 1)
            expected_mem[i] = {DATA_WIDTH{1'b0}};
        check_reads(0, 1);
        @(negedge clk);
        reset = 0;

        // Full-word writes and asynchronous dual-port reads.
        do_write(6, 32'h12345678, {BYTE_LANES{1'b1}}, 1'b1);
        check_reads(6, 0);

        // Partial writes: low byte, then bytes 1 and 3.
        do_write(6, 32'h000000AA, {{(BYTE_LANES-1){1'b0}},1'b1}, 1'b1);
        check_reads(6, 6);

        if (BYTE_LANES >= 4)
            do_write(6, 32'hCC00BB00, 4'b1010, 1'b1);
        check_reads(6, 6);

        // Forwarding of a full write before the active clock edge.
        do_write(9, 32'hDEADBEEF, {BYTE_LANES{1'b1}}, 1'b1);
        check_reads(6, 9);

        // Register zero must remain zero even when a write is attempted.
        do_write(0, {DATA_WIDTH{1'b1}}, {BYTE_LANES{1'b1}}, 1'b1);
        check_reads(0, 6);

        // Disabled write must not change storage.
        do_write(6, {DATA_WIDTH{1'b0}}, {BYTE_LANES{1'b1}}, 1'b0);
        check_reads(6, 9);

        // No byte lanes enabled: a write transaction changes nothing.
        do_write(9, {DATA_WIDTH{1'b1}}, {BYTE_LANES{1'b0}}, 1'b1);
        check_reads(9, 6);

        // Boundary register.
        do_write(NUM_REG-1, 32'hCAFEBABE, {BYTE_LANES{1'b1}}, 1'b1);
        check_reads(NUM_REG-1, 0);

        // Randomized sequence, deterministic seed.
        for (j = 0; j < 100; j = j + 1) begin
            random_data = $random(seed);
            random_be = $random(seed);
            i = ($random(seed) & 32'h7fffffff) % NUM_REG;
            if (i == 0) i = 1;
            do_write(i, random_data, random_be, 1'b1);
            check_reads(i, (i + 1) % NUM_REG);
        end

        // Check invalid addresses when the address bus can represent one.
        if ((1 << ADDR_WIDTH) > NUM_REG) begin
            @(negedge clk);
            read_address1 = NUM_REG;
            read_address2 = 0;
            #1;
            check_value(read_data1, {DATA_WIDTH{1'b0}}, "out-of-range read");
            check_value(read_data2, {DATA_WIDTH{1'b0}}, "zero register read");
            write_address = NUM_REG;
            write_data = {DATA_WIDTH{1'b1}};
            byte_enable = {BYTE_LANES{1'b1}};
            writeenable = 1;
            @(posedge clk);
            #1;
            @(negedge clk);
            writeenable = 0;
        end

        // Reset after data has been written.
        @(negedge clk);
        reset = 1;
        @(posedge clk);
        #1;
        for (i = 0; i < NUM_REG; i = i + 1)
            expected_mem[i] = {DATA_WIDTH{1'b0}};
        check_reads(1, NUM_REG-1);
        @(negedge clk);
        reset = 0;

        $display("\n==================================================");
        $display("TESTS RUN: %0d", tests);
        $display("ERRORS   : %0d", errors);
        if (errors == 0)
            $display("RESULT   : ALL TESTS PASSED");
        else
            $display("RESULT   : TEST FAILED");
        $display("==================================================");
        $finish;
    end

endmodule
