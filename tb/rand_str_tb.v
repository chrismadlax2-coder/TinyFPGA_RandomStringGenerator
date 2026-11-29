`timescale 1ns / 1ps

module rand_str_tb;
    reg clk = 1'b0;
    always #10 clk = ~clk;

    reg reset   = 1'b1;
    reg trigger = 1'b0;

    wire       wr_en;
    wire [7:0] wr_addr;
    wire [7:0] wr_data;
    wire       gen_done;
    wire       gen_busy;

    rand_str_gen #(
        .SEED(32'hA5C3_F197)
    ) u_gen (
        .clk    (clk),
        .reset  (reset),
        .trigger(trigger),
        .wr_en  (wr_en),
        .wr_addr(wr_addr),
        .wr_data(wr_data),
        .done   (gen_done),
        .busy   (gen_busy)
    );

    // Channel 1: valid/ready stream (exercising backpressure & 32-byte USB-like pauses)
    wire [7:0] stream_data;
    wire       stream_valid;
    reg        stream_ready = 1'b0;
    wire       stream_busy;

    buf_tx #(
        .APPEND_CRLF(1)
    ) u_stream_tx (
        .clk     (clk),
        .reset   (reset),
        .wr_en   (wr_en),
        .wr_addr (wr_addr),
        .wr_data (wr_data),
        .start   (gen_done),
        .tx_data (stream_data),
        .tx_valid(stream_valid),
        .tx_ready(stream_ready),
        .busy    (stream_busy)
    );

    // Channel 2: UART TX
    localparam integer SIM_CLK_FREQ = 1_000_000;
    localparam integer SIM_BAUD     = 250_000; // 4 clocks per bit
    localparam integer SIM_CPB      = SIM_CLK_FREQ / SIM_BAUD;

    wire [7:0] uart_data;
    wire       uart_valid;
    wire       uart_ready;
    wire       uart_busy;
    wire       uart_pin;

    buf_tx #(
        .APPEND_CRLF(1)
    ) u_uart_buf (
        .clk     (clk),
        .reset   (reset),
        .wr_en   (wr_en),
        .wr_addr (wr_addr),
        .wr_data (wr_data),
        .start   (gen_done),
        .tx_data (uart_data),
        .tx_valid(uart_valid),
        .tx_ready(uart_ready),
        .busy    (uart_busy)
    );

    uart_tx #(
        .CLK_FREQ(SIM_CLK_FREQ),
        .BAUD    (SIM_BAUD)
    ) u_uart_tx (
        .clk     (clk),
        .reset   (reset),
        .tx_data (uart_data),
        .tx_valid(uart_valid),
        .tx_ready(uart_ready),
        .tx_pin  (uart_pin)
    );

    reg [7:0] msg1_stream [0:257];
    reg [7:0] msg1_uart   [0:257];
    reg [7:0] msg2_stream [0:257];

    integer errors = 0;

    function is_upper_alnum(input [7:0] c);
        begin
            is_upper_alnum = ((c >= 8'h30 && c <= 8'h39) || (c >= 8'h41 && c <= 8'h5A));
        end
    endfunction

    task receive_uart_byte(output [7:0] rx_byte);
        integer b;
        begin
            @(negedge uart_pin);
            repeat (SIM_CPB / 2) @(posedge clk);
            if (uart_pin !== 1'b0) begin
                $display("FAIL: Invalid UART start bit");
                errors = errors + 1;
            end
            for (b = 0; b < 8; b = b + 1) begin
                repeat (SIM_CPB) @(posedge clk);
                rx_byte[b] = uart_pin;
            end
            repeat (SIM_CPB) @(posedge clk);
            if (uart_pin !== 1'b1) begin
                $display("FAIL: Invalid UART stop bit");
                errors = errors + 1;
            end
        end
    endtask

    integer s_idx, u_idx, i, diffs;
    reg [7:0] rx_b;

    initial begin
        repeat (5) @(negedge clk);
        reset = 1'b0;
        repeat (5) @(negedge clk);

        // --- Burst 1 ---
        trigger = 1'b1;
        @(negedge clk);
        trigger = 1'b0;

        fork
            begin
                s_idx = 0;
                while (s_idx < 258) begin
                    @(posedge clk);
                    if (stream_valid && stream_ready) begin
                        msg1_stream[s_idx] = stream_data;
                        s_idx = s_idx + 1;
                    end
                    // Simulate USB 32-byte packet bursts with pauses
                    if ((s_idx % 32) == 31 && stream_ready)
                        stream_ready <= 1'b0;
                    else
                        stream_ready <= ~stream_ready;
                end
                @(posedge clk);
                if (stream_valid !== 1'b0) begin
                    $display("FAIL: stream_valid did not deassert after 258 bytes");
                    errors = errors + 1;
                end
            end

            begin
                for (u_idx = 0; u_idx < 258; u_idx = u_idx + 1) begin
                    receive_uart_byte(rx_b);
                    msg1_uart[u_idx] = rx_b;
                end
            end
        join

        // Validate Burst 1
        for (i = 0; i < 256; i = i + 1) begin
            if (!is_upper_alnum(msg1_stream[i])) begin
                $display("FAIL: msg1_stream[%0d] = 0x%02x not in [0-9A-Z]", i, msg1_stream[i]);
                errors = errors + 1;
            end
            if (msg1_stream[i] !== msg1_uart[i]) begin
                $display("FAIL: mismatch at [%0d]: stream=0x%02x uart=0x%02x",
                         i, msg1_stream[i], msg1_uart[i]);
                errors = errors + 1;
            end
        end
        if (msg1_stream[256] !== 8'h0D || msg1_stream[257] !== 8'h0A ||
            msg1_uart[256]   !== 8'h0D || msg1_uart[257]   !== 8'h0A) begin
            $display("FAIL: missing CRLF terminator");
            errors = errors + 1;
        end

        // --- Burst 2 (verify PRNG produces a different 256-byte string) ---
        repeat (17) @(negedge clk);
        trigger = 1'b1;
        @(negedge clk);
        trigger = 1'b0;

        stream_ready = 1'b1;
        s_idx = 0;
        while (s_idx < 258) begin
            @(posedge clk);
            if (stream_valid && stream_ready) begin
                msg2_stream[s_idx] = stream_data;
                s_idx = s_idx + 1;
            end
        end

        diffs = 0;
        for (i = 0; i < 256; i = i + 1) begin
            if (!is_upper_alnum(msg2_stream[i])) begin
                $display("FAIL: msg2_stream[%0d] = 0x%02x not in [0-9A-Z]", i, msg2_stream[i]);
                errors = errors + 1;
            end
            if (msg2_stream[i] !== msg1_stream[i])
                diffs = diffs + 1;
        end
        if (diffs < 200) begin
            $display("FAIL: Burst 2 too similar to Burst 1 (only %0d diffs)", diffs);
            errors = errors + 1;
        end

        if (errors == 0) begin
            $display("PASS: Burst 1 & 2 verified (256 chars [0-9A-Z] + CRLF, %0d/256 diffs between bursts)!", diffs);
        end else begin
            $display("FAIL: %0d error(s) detected.", errors);
            $fatal(1);
        end
        $finish;
    end

    initial begin
        #5_000_000;
        $display("FAIL: Simulation timed out!");
        $fatal(1);
    end
endmodule
