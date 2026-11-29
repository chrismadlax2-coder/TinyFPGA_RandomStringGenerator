// Stores a 256-byte message in BRAM and streams it over a valid/ready interface
// with zero bubbles (optionally appending "\r\n").
module buf_tx #(
    parameter integer APPEND_CRLF = 1
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       wr_en,
    input  wire [7:0] wr_addr,
    input  wire [7:0] wr_data,
    input  wire       start,
    output wire [7:0] tx_data,
    output wire       tx_valid,
    input  wire       tx_ready,
    output wire       busy
);

    localparam [8:0] LAST_IDX = (APPEND_CRLF != 0) ? 9'd257 : 9'd255;

    reg [7:0] mem [0:255];
    reg [7:0] ram_dout = 8'd0;

    reg       sending = 1'b0;
    reg [8:0] idx     = 9'd0;

    // Lookahead read address so ram_dout always aligns with idx (1-cycle sync RAM)
    wire [7:0] ram_raddr = (!sending) ? 8'd0 :
                           (tx_ready ? (idx[7:0] + 8'd1) : idx[7:0]);

    always @(posedge clk) begin
        if (wr_en) begin
            mem[wr_addr] <= wr_data;
        end
        ram_dout <= mem[ram_raddr];
    end

    assign busy     = sending;
    assign tx_valid = sending;
    assign tx_data  = (idx == 9'd256) ? 8'h0D : // '\r'
                      (idx == 9'd257) ? 8'h0A : // '\n'
                      ram_dout;

    always @(posedge clk) begin
        if (reset) begin
            sending <= 1'b0;
            idx     <= 9'd0;
        end else if (!sending) begin
            if (start) begin
                sending <= 1'b1;
                idx     <= 9'd0;
            end
        end else if (tx_ready) begin
            if (idx == LAST_IDX) begin
                sending <= 1'b0;
                idx     <= 9'd0;
            end else begin
                idx <= idx + 9'd1;
            end
        end
    end

endmodule
