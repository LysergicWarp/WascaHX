`timescale 1ns / 1ps

// Stand-ins for the ECP5 parts Icarus does not know
module pll_25_133 (input clk_in_25, output reg clk_out_50, output reg clk_out_133);
    initial begin
        clk_out_50 = 0;
        clk_out_133 = 0;
    end
    always #10 clk_out_50 = ~clk_out_50;
    always #3.448 clk_out_133 = ~clk_out_133;
endmodule

module DELAYG #(parameter DEL_MODE = "", parameter DEL_VALUE = 0) (input A, output Z);
    assign Z = A;
endmodule
