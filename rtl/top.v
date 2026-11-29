// TinyFPGA BX Test Program:
// 1. Slowly blinks the onboard boot/user LED (pin B3): 1s ON / 1s OFF (0.5 Hz)
// 2. Every 15 seconds, generates a 256-byte random string containing only
//    uppercase English letters (A-Z) and Arabic numerals (0-9), and sends it
//    (terminated by "\r\n") over:
//    - Native USB Virtual Serial Port (USB CDC ACM on USBP/USBN/USBPU)
//    - Hardware 3.3V TTL UART TX (115200 8N1 on PIN_1 / pin A2)

module top (
    input  wire CLK,    // 16 MHz clock (B2)
    output wire LED,    // Onboard Boot/User LED (B3)
    inout  wire USBP,   // USB D+ (B4)
    inout  wire USBN,   // USB D- (A4)
    output wire USBPU,  // USB D+ 1.5k pull-up enable (A3)
    output wire PIN_1   // Optional 115200-8N1 UART TX (A2)
);

    // -------------------------------------------------------------------------
    // 1. 48 MHz PLL clock (required for Full-Speed 12 Mbps USB soft core)
    // -------------------------------------------------------------------------
    wire clk_48mhz;
    wire clk_locked;

    pll u_pll (
        .clock_in (CLK),
        .clock_out(clk_48mhz),
        .locked   (clk_locked)
    );

    // Power-on reset: stay in reset until PLL locks + 32 clock cycles
    reg [5:0] reset_cnt = 6'd0;
    wire      reset     = ~reset_cnt[5];

    always @(posedge clk_48mhz) begin
        if (clk_locked) begin
            reset_cnt <= reset_cnt + reset;
        end
    end

    // -------------------------------------------------------------------------
    // 2. Slow LED blink (1s ON, 1s OFF -> 0.5 Hz) & 15-second TX trigger
    // -------------------------------------------------------------------------
    localparam [25:0] ONE_SEC_TICKS = 26'd48_000_000 - 26'd1;
    localparam [3:0]  INTERVAL_SECS = 4'd15;

    reg [25:0] sec_cnt      = 26'd0;
    reg [3:0]  interval_cnt = 4'd0;
    reg        led_state    = 1'b0;
    reg        send_trigger = 1'b0;

    always @(posedge clk_48mhz) begin
        if (reset) begin
            sec_cnt      <= 26'd0;
            interval_cnt <= 4'd0;
            led_state    <= 1'b0;
            send_trigger <= 1'b0;
        end else begin
            send_trigger <= 1'b0;
            if (sec_cnt == ONE_SEC_TICKS) begin
                sec_cnt   <= 26'd0;
                led_state <= ~led_state;
                if (interval_cnt == (INTERVAL_SECS - 4'd1)) begin
                    interval_cnt <= 4'd0;
                    send_trigger <= 1'b1;
                end else begin
                    interval_cnt <= interval_cnt + 4'd1;
                end
            end else begin
                sec_cnt <= sec_cnt + 26'd1;
            end
        end
    end

    assign LED = led_state;

    // -------------------------------------------------------------------------
    // 3. 256-byte Random [0-9A-Z] String Generator
    // -------------------------------------------------------------------------
    wire       gen_wr_en;
    wire [7:0] gen_wr_addr;
    wire [7:0] gen_wr_data;
    wire       gen_done;
    wire       gen_busy;

    wire       usb_buf_busy;
    wire       pin_buf_busy;

    // Never let an unconnected USB host block PIN_1 UART generation
    wire gen_start = send_trigger && !gen_busy && !pin_buf_busy;

    // Latch whether USB buffer is free at start of generation so USB never gets a partial update
    reg usb_capture_en = 1'b0;
    always @(posedge clk_48mhz) begin
        if (reset) begin
            usb_capture_en <= 1'b0;
        end else if (gen_start) begin
            usb_capture_en <= !usb_buf_busy;
        end else if (gen_done) begin
            usb_capture_en <= 1'b0;
        end
    end

    rand_str_gen #(
        .SEED(32'hA5C3_F197)
    ) u_rand_gen (
        .clk    (clk_48mhz),
        .reset  (reset),
        .trigger(gen_start),
        .wr_en  (gen_wr_en),
        .wr_addr(gen_wr_addr),
        .wr_data(gen_wr_data),
        .done   (gen_done),
        .busy   (gen_busy)
    );

    // -------------------------------------------------------------------------
    // 4. Native USB CDC Virtual Serial Port
    // -------------------------------------------------------------------------
    wire [7:0]  usb_tx_data;
    wire        usb_tx_valid;
    wire        usb_tx_ready;

    wire [7:0]  usb_rx_data;
    wire        usb_rx_valid;
    wire [11:0] usb_debug;

    buf_tx #(
        .APPEND_CRLF(1)
    ) u_usb_buf_tx (
        .clk     (clk_48mhz),
        .reset   (reset),
        .wr_en   (gen_wr_en && usb_capture_en),
        .wr_addr (gen_wr_addr),
        .wr_data (gen_wr_data),
        .start   (gen_done && usb_capture_en),
        .tx_data (usb_tx_data),
        .tx_valid(usb_tx_valid),
        .tx_ready(usb_tx_ready),
        .busy    (usb_buf_busy)
    );

    usb_uart u_usb_uart (
        .clk_48mhz     (clk_48mhz),
        .reset         (reset),
        .pin_usb_p     (USBP),
        .pin_usb_n     (USBN),
        .uart_in_data  (usb_tx_data),
        .uart_in_valid (usb_tx_valid),
        .uart_in_ready (usb_tx_ready),
        .uart_out_data (usb_rx_data),
        .uart_out_valid(usb_rx_valid),
        .uart_out_ready(1'b1), // Drain any host->FPGA bytes so USB OUT never stalls
        .debug         (usb_debug)
    );

    // Enable 1.5k pull-up on USB D+ so host enumerates this USB device
    assign USBPU = 1'b1;

    // -------------------------------------------------------------------------
    // 5. Optional Hardware UART TX on PIN_1 (115200 baud, 8N1)
    // -------------------------------------------------------------------------
    wire [7:0] pin_tx_data;
    wire       pin_tx_valid;
    wire       pin_tx_ready;

    buf_tx #(
        .APPEND_CRLF(1)
    ) u_pin_buf_tx (
        .clk     (clk_48mhz),
        .reset   (reset),
        .wr_en   (gen_wr_en),
        .wr_addr (gen_wr_addr),
        .wr_data (gen_wr_data),
        .start   (gen_done),
        .tx_data (pin_tx_data),
        .tx_valid(pin_tx_valid),
        .tx_ready(pin_tx_ready),
        .busy    (pin_buf_busy)
    );

    uart_tx #(
        .CLK_FREQ(48_000_000),
        .BAUD    (115_200)
    ) u_pin_uart (
        .clk     (clk_48mhz),
        .reset   (reset),
        .tx_data (pin_tx_data),
        .tx_valid(pin_tx_valid),
        .tx_ready(pin_tx_ready),
        .tx_pin  (PIN_1)
    );

endmodule
