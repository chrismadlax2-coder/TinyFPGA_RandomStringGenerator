// Simple 8N1 UART transmitter with valid/ready input interface.
module uart_tx #(
    parameter integer CLK_FREQ = 48_000_000,
    parameter integer BAUD     = 115_200
) (
    input  wire       clk,
    input  wire       reset,
    input  wire [7:0] tx_data,
    input  wire       tx_valid,
    output wire       tx_ready,
    output wire       tx_pin
);

    localparam integer CLKS_PER_BIT = (CLK_FREQ + (BAUD / 2)) / BAUD;
    localparam integer CNT_WIDTH    = $clog2(CLKS_PER_BIT);

    reg                 busy      = 1'b0;
    reg [9:0]           shift_reg = 10'h3FF;
    reg [3:0]           bit_idx   = 4'd0;
    reg [CNT_WIDTH-1:0] clk_cnt   = {CNT_WIDTH{1'b0}};

    assign tx_ready = !busy;
    assign tx_pin   = shift_reg[0];

    always @(posedge clk) begin
        if (reset) begin
            busy      <= 1'b0;
            shift_reg <= 10'h3FF;
            bit_idx   <= 4'd0;
            clk_cnt   <= {CNT_WIDTH{1'b0}};
        end else if (!busy) begin
            if (tx_valid) begin
                busy      <= 1'b1;
                shift_reg <= {1'b1, tx_data, 1'b0}; // Stop(1), Data[7:0], Start(0)
                bit_idx   <= 4'd0;
                clk_cnt   <= {CNT_WIDTH{1'b0}};
            end
        end else begin
            if (clk_cnt == CLKS_PER_BIT - 1) begin
                clk_cnt <= {CNT_WIDTH{1'b0}};
                if (bit_idx == 4'd9) begin
                    busy      <= 1'b0;
                    shift_reg <= 10'h3FF;
                    bit_idx   <= 4'd0;
                end else begin
                    shift_reg <= {1'b1, shift_reg[9:1]};
                    bit_idx   <= bit_idx + 4'd1;
                end
            end else begin
                clk_cnt <= clk_cnt + 1'b1;
            end
        end
    end

endmodule
