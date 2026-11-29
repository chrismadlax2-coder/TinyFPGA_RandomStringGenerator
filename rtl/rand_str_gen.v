// Generates 256 uniform random ASCII characters from [0-9A-Z] using a
// continuously running 32-bit xorshift PRNG with exact rejection sampling (< 36).
module rand_str_gen #(
    parameter [31:0] SEED = 32'hA5C3_F197
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       trigger,
    output reg        wr_en,
    output reg  [7:0] wr_addr,
    output reg  [7:0] wr_data,
    output reg        done,
    output wire       busy
);

    // Free-running 32-bit xorshift PRNG (period 2^32 - 1)
    reg [31:0] prng = SEED;
    wire [31:0] xs1 = prng ^ (prng << 13);
    wire [31:0] xs2 = xs1  ^ (xs1  >> 17);
    wire [31:0] xs3 = xs2  ^ (xs2  << 5);

    wire [5:0] cand       = prng[5:0];
    wire       cand_valid = (cand < 6'd36);
    wire [7:0] cand_ascii = (cand < 6'd10)
                            ? (8'h30 + {2'b00, cand})          // '0'..'9'
                            : (8'h41 + {2'b00, cand - 6'd10}); // 'A'..'Z'

    reg       generating = 1'b0;
    reg [7:0] gen_idx    = 8'd0;

    assign busy = generating;

    always @(posedge clk) begin
        if (reset) begin
            prng       <= SEED;
            generating <= 1'b0;
            gen_idx    <= 8'd0;
            wr_en      <= 1'b0;
            wr_addr    <= 8'd0;
            wr_data    <= 8'd0;
            done       <= 1'b0;
        end else begin
            // Always advance PRNG every clock cycle for continuous mixing
            prng  <= (xs3 == 32'd0) ? SEED : xs3;
            wr_en <= 1'b0;
            done  <= 1'b0;

            if (!generating) begin
                if (trigger) begin
                    generating <= 1'b1;
                    gen_idx    <= 8'd0;
                end
            end else if (cand_valid) begin
                wr_en   <= 1'b1;
                wr_addr <= gen_idx;
                wr_data <= cand_ascii;

                if (gen_idx == 8'd255) begin
                    generating <= 1'b0;
                    gen_idx    <= 8'd0;
                    done       <= 1'b1;
                end else begin
                    gen_idx <= gen_idx + 8'd1;
                end
            end
        end
    end

endmodule
