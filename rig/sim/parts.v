`timescale 1ns / 1ps

// Stand-ins for the ECP5 parts Icarus does not know
module pll_25_145 (input clk_in_25, output reg clk_out_48, output reg clk_out_145);
    initial begin
        clk_out_48 = 0;
        clk_out_145 = 0;
    end
    // 48.33 and 145 MHz, 3 to 1 with the rising edges together, as the PLL's setting gives them
    always #10.344 clk_out_48 = ~clk_out_48;
    always #3.448 clk_out_145 = ~clk_out_145;
endmodule

module DELAYG #(parameter DEL_MODE = "", parameter DEL_VALUE = 0) (input A, output Z);
    assign Z = A;
endmodule
