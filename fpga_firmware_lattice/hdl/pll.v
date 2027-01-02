`include "timescale.v"

// 145 MHz and a third of it, 48.33 MHz, from 25 MHz. The VCO runs at 725 MHz. The third output is
// 25 MHz and only closes the loop, which keeps the phase detector at 25 MHz. The dividers, phases
// and tied inputs are those Lattice Diamond 3.14 generates for these frequencies.

module pll_25_145(input clk_in_25, output clk_out_48, output clk_out_145);
    wire feedback;

    (* ICP_CURRENT="6" *) (* LPF_RESISTOR="16" *) (* MFG_ENABLE_FILTEROPAMP="1" *) (* MFG_GMCREF_SEL="2" *)
    EHXPLLL #(
        .PLLRST_ENA("DISABLED"),
        .INTFB_WAKE("DISABLED"),
        .STDBY_ENABLE("DISABLED"),
        .DPHASE_SOURCE("DISABLED"),
        .CLKOP_FPHASE(0),
        .CLKOP_CPHASE(4),
        .CLKOS_FPHASE(0),
        .CLKOS_CPHASE(14),
        .CLKOS2_FPHASE(0),
        .CLKOS2_CPHASE(28),
        .OUTDIVIDER_MUXA("DIVA"),
        .OUTDIVIDER_MUXB("DIVB"),
        .OUTDIVIDER_MUXC("DIVC"),
        .CLKOP_ENABLE("ENABLED"),
        .CLKOS_ENABLE("ENABLED"),
        .CLKOS2_ENABLE("ENABLED"),
        .CLKOP_DIV(5),
        .CLKOS_DIV(15),
        .CLKOS2_DIV(29),
        .CLKFB_DIV(1),
        .CLKI_DIV(1),
        .FEEDBK_PATH("CLKOS2")
    ) pll_i (
        .CLKI(clk_in_25),
        .CLKFB(feedback),
        .CLKOP(clk_out_145),
        .CLKOS(clk_out_48),
        .CLKOS2(feedback),
        .RST(1'b0),
        .STDBY(1'b0),
        .PHASESEL0(1'b0),
        .PHASESEL1(1'b0),
        .PHASEDIR(1'b0),
        .PHASESTEP(1'b0),
        .PHASELOADREG(1'b0),
        .PLLWAKESYNC(1'b0),
        .ENCLKOP(1'b0),
        .ENCLKOS(1'b0),
        .ENCLKOS2(1'b0),
        .ENCLKOS3(1'b0)
    );
endmodule

/*module pll_25_133 (
    input  wire clk_in_25,    // example: 100 MHz
    output wire clk_out_50,
    output wire clk_out_133
);

    wire clkfb;
    wire clk_mmcm_133;
    wire clk_mmcm_50;

    MMCME2_BASE #(
        .BANDWIDTH("OPTIMIZED"),
        .CLKIN1_PERIOD(40.000),     // 25 MHz input
        .DIVCLK_DIVIDE(1),

        // VCO = 25 * 32 / 1 = 800 MHz
        .CLKFBOUT_MULT_F(32.0),

        // Target divide = 16/3 = 5.333..., not exactly possible on 7-series MMCM.
        // Nearest 1/8-step options:
        //   5.375 -> 800/5.375 = 148.837 MHz
        //   5.250 -> 800/5.250 = 152.381 MHz
        .CLKOUT0_DIVIDE_F(16),
        .CLKOUT1_DIVIDE(6),

        .CLKOUT0_PHASE(0.0),
        .CLKOUT0_DUTY_CYCLE(0.5)
    ) mmcm_i (
        .CLKIN1   (clk_in_25),
        .RST      (0),
        .CLKFBIN  (clkfb),
        .CLKFBOUT (clkfb),
        .CLKOUT0  (clk_mmcm_50),
        .CLKOUT1  (clk_mmcm_133),
        .LOCKED   ()
    );

    BUFG bufg_clk_out133 (
        .I(clk_mmcm_133),
        .O(clk_out_133)
    );

    BUFG bufg_clk_out50 (
        .I(clk_mmcm_50),
        .O(clk_out_50)
    );

endmodule*/

/*module pll_25_133 (
    input  wire clki,
    //input  wire rst_n,
    output reg  clko = 0,
    //output reg  locked  = 0
);

    time last_ref_edge = 0;
    time ref_period    = 0;
    time out_half_per  = 0;
    reg  locked;

    initial begin
        clko = 0;
        locked  = 0;
    end

    // Measure reference clock period
    always @(posedge clki or negedge rst_n) begin
        //if (!rst_n) begin
        //    last_ref_edge <= 0;
        //    ref_period    <= 0;
        //    out_half_per  <= 0;
        //    locked        <= 0;
        //end else begin
            if (last_ref_edge != 0) begin
                ref_period   <= $time - last_ref_edge;
                // fout = fin * 16/3
                // Tout = Tref * 3/16
                // half period = Tref * 3/32
                out_half_per <= (($time - last_ref_edge) * 3) / 32;
                locked       <= 1;
            end
            last_ref_edge <= $time;
        //end
    end

    // Generate PLL output clock after lock
    initial begin
        forever begin
            wait(locked && out_half_per > 0);
            #(out_half_per) clko = ~clko;
        end
    end

endmodule */
