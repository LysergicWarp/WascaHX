`include "timescale.v"

// 64 bytes between the USB bus and the packet engines. room falls with four places left, for the
// bytes already on their way.
module byte_fifo (
    input wire clock,

    input wire [7:0] in_data,
    input wire in_valid,
    output wire room,

    output wire [7:0] out_data,
    output wire out_valid,
    input wire out_taken
);

    reg [7:0] memory [0:63];
    reg [6:0] in_at, out_at;

    initial begin
        in_at = 0;
        out_at = 0;
    end

    wire [6:0] used = in_at - out_at;

    assign room = used < 7'd60;
    assign out_valid = used != 0;
    assign out_data = memory[out_at[5:0]];

    always @(posedge clock) begin
        if (in_valid) begin
            memory[in_at[5:0]] <= in_data;
            in_at <= in_at + 7'd1;
        end
        if (out_valid && out_taken)
            out_at <= out_at + 7'd1;
    end

endmodule
