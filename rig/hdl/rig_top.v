`include "timescale.v"

// The rig's gateware on Wasca's v1.10 pins, with the USB chip on pins that board leaves free.
module rig_top (
    input wire clk_25,
    output wire [5:0] led,
    input wire saturn_reset_n,

    inout wire [7:0] usb_data,
    input wire usb_rxf_n,
    input wire usb_txe_n,
    output wire usb_rd_n,
    output wire usb_wr_n,
    output wire usb_siwu_n,

    input wire [24:1] abus_address,
    inout wire [15:0] abus_data,
    input wire [2:0] abus_chipselect,
    input wire abus_read,
    input wire [1:0] abus_write,
    output wire abus_interrupt,
    output wire abus_direction,
    output wire abus_interrupt_disable_out,
    output wire abus_buffers_enable,

    output wire [12:0] sdram_addr,
    output wire [1:0] sdram_ba,
    output wire sdram_cas_n,
    output wire sdram_cke,
    output wire sdram_cs_n,
    inout wire [15:0] sdram_dq,
    output wire [1:0] sdram_dqm,
    output wire sdram_ras_n,
    output wire sdram_we_n,
    output wire sdram_clk,

    output wire [12:0] sdram2_addr,
    output wire [1:0] sdram2_ba,
    output wire sdram2_cas_n,
    output wire sdram2_cke,
    output wire sdram2_cs_n,
    inout wire [15:0] sdram2_dq,
    output wire [1:0] sdram2_dqm,
    output wire sdram2_ras_n,
    output wire sdram2_we_n,
    output wire sdram2_clk,

    // High leaves the console's sound to the CD block
    output wire ssel,
    output wire i2s_bclk,
    output wire i2s_lrclk,
    output wire i2s_dout
);

    wire clk_48;
    wire clk_145;

    pll_25_145 pll (
        .clk_in_25(clk_25),
        .clk_out_48(clk_48),
        .clk_out_145(clk_145)
    );

    rig_core core (
        .clock(clk_48),
        .sdram_clock(clk_145),
        .led(led),
        .saturn_reset_n(saturn_reset_n),

        .usb_data(usb_data),
        .usb_rxf_n(usb_rxf_n),
        .usb_txe_n(usb_txe_n),
        .usb_rd_n(usb_rd_n),
        .usb_wr_n(usb_wr_n),
        .usb_siwu_n(usb_siwu_n),

        .abus_address(abus_address),
        .abus_data(abus_data),
        .abus_chipselect(abus_chipselect),
        .abus_read(abus_read),
        .abus_write(abus_write),
        .abus_interrupt(abus_interrupt),
        .abus_direction(abus_direction),
        .abus_interrupt_disable_out(abus_interrupt_disable_out),

        .sdram_addr(sdram_addr),
        .sdram_ba(sdram_ba),
        .sdram_cas_n(sdram_cas_n),
        .sdram_cke(sdram_cke),
        .sdram_cs_n(sdram_cs_n),
        .sdram_dq(sdram_dq),
        .sdram_dqm(sdram_dqm),
        .sdram_ras_n(sdram_ras_n),
        .sdram_we_n(sdram_we_n),
        .sdram_clk(sdram_clk),

        .sdram2_addr(sdram2_addr),
        .sdram2_ba(sdram2_ba),
        .sdram2_cas_n(sdram2_cas_n),
        .sdram2_cke(sdram2_cke),
        .sdram2_cs_n(sdram2_cs_n),
        .sdram2_dq(sdram2_dq),
        .sdram2_dqm(sdram2_dqm),
        .sdram2_ras_n(sdram2_ras_n),
        .sdram2_we_n(sdram2_we_n),
        .sdram2_clk(sdram2_clk)
    );

    assign abus_buffers_enable = 1'b0;
    assign ssel = 1'b1;
    assign i2s_bclk = 1'b0;
    assign i2s_lrclk = 1'b0;
    assign i2s_dout = 1'b0;

endmodule
