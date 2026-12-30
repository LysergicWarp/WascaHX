`include "timescale.v"

// Reads a run of words from cart memory and gives it out as bytes, in the Saturn's byte order. The
// next word is fetched while the last one's bytes go out.
module block_reader (
    input wire clock,

    input wire start,
    input wire [24:0] address,
    input wire [15:0] words,
    output wire busy,

    output wire mem_request,
    output wire [24:0] mem_address,
    input wire mem_done,
    input wire [15:0] mem_data,

    output wire [7:0] data,
    output wire valid,
    input wire ready
);

    reg [24:0] at;
    reg [15:0] left;
    reg [15:0] spare, word;
    reg spare_valid;
    reg [1:0] bytes;

    initial begin
        at = 0;
        left = 0;
        spare = 0;
        word = 0;
        spare_valid = 0;
        bytes = 0;
    end

    assign busy = (left != 0) || spare_valid || (bytes != 0);
    assign mem_request = (left != 0) && !spare_valid;
    assign mem_address = at;
    assign data = word[7:0];
    assign valid = bytes != 0;

    always @(posedge clock) begin
        if (start) begin
            at <= address;
            left <= words;
        end
        else if (mem_done) begin
            spare <= mem_data;
            spare_valid <= 1'b1;
            at <= at + 25'd1;
            left <= left - 16'd1;
        end

        if (spare_valid && ((bytes == 0) || ((bytes == 2'd1) && ready))) begin
            word <= spare;
            spare_valid <= 0;
            bytes <= 2'd2;
        end
        else if (valid && ready) begin
            word <= {8'd0, word[15:8]};
            bytes <= bytes - 2'd1;
        end
    end

endmodule
