`include "timescale.v"

// The rig's side of the cartridge: the USB link, the FPGA's CPU and Wasca's memory bridge.
//
// The CPU has 16 KB, program and data. Its map:
//   00000000h  memory
//   01000000h  the bridge's registers
//   02000000h  LEDs
//   02000004h  status, read only: bit 0 is SYSRES's level, bits 31 to 16 count the restarts
//   02000008h  the cartridge ID the PC asks for, read only
//   10000000h  cart memory, a 16-bit word at every fourth address
module rig_core (
    input wire clock,
    input wire sdram_clock,

    output reg [5:0] led,

    // SYSRES as the slot has it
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
    output wire sdram2_clk
);

    reg [5:0] start_count;
    wire running = &start_count;

    // SYSRES counts once it has been low for 16 clocks, and as over once high for 16
    reg reset_1, reset_2;
    reg [3:0] reset_steady;
    reg saturn_reset;
    reg [15:0] restarts;

    initial begin
        led = 0;
        start_count = 0;
        reset_1 = 0;
        reset_2 = 0;
        reset_steady = 0;
        saturn_reset = 0;
        restarts = 0;
    end

    always @(posedge clock) begin
        if (!running)
            start_count <= start_count + 6'd1;

        reset_1 <= !saturn_reset_n;
        reset_2 <= reset_1;
        if (reset_2 == saturn_reset)
            reset_steady <= 0;
        else begin
            reset_steady <= reset_steady + 4'd1;
            if (reset_steady == 4'd15) begin
                saturn_reset <= reset_2;
                if (reset_2)
                    restarts <= restarts + 16'd1;
            end
        end
    end

    wire [31:0] status = {restarts, 15'd0, !saturn_reset};
    wire [15:0] cart_id;

    // ---- USB ----

    wire [7:0] rx_bus_data, rx_data, tx_bus_data;
    wire rx_bus_valid, rx_room, rx_valid, rx_taken;
    wire tx_bus_valid, tx_bus_taken, tx_room;
    reg flush;

    usb_fifo usb (
        .clock(clock),
        .usb_data(usb_data),
        .usb_rxf_n(usb_rxf_n),
        .usb_txe_n(usb_txe_n),
        .usb_rd_n(usb_rd_n),
        .usb_wr_n(usb_wr_n),
        .usb_siwu_n(usb_siwu_n),
        .rx_data(rx_bus_data),
        .rx_valid(rx_bus_valid),
        .rx_room(rx_room),
        .tx_data(tx_bus_data),
        .tx_valid(tx_bus_valid),
        .tx_taken(tx_bus_taken),
        .flush(flush)
    );

    byte_fifo rx_fifo (
        .clock(clock),
        .in_data(rx_bus_data),
        .in_valid(rx_bus_valid),
        .room(rx_room),
        .out_data(rx_data),
        .out_valid(rx_valid),
        .out_taken(rx_taken)
    );

    // One packet at a time goes out. The three sources (commands, stream, monitor) take turns when
    // more than one waits, so a command's reply is behind two packets at most.
    wire [2:0] tx_want, tx_end, tx_source_valid;
    wire [7:0] tx_source_data [0:2];
    reg [2:0] tx_grant;
    reg [1:0] tx_last;
    wire [1:0] tx_pick = tx_grant[2:1];

    reg [1:0] tx_next;
    always @*
        case (tx_last)
            2'd0: tx_next = tx_want[1] ? 2'd1 : tx_want[2] ? 2'd2 : 2'd0;
            2'd1: tx_next = tx_want[2] ? 2'd2 : tx_want[0] ? 2'd0 : 2'd1;
            default: tx_next = tx_want[0] ? 2'd0 : tx_want[1] ? 2'd1 : 2'd2;
        endcase

    byte_fifo tx_fifo (
        .clock(clock),
        .in_data(tx_source_data[tx_pick]),
        .in_valid(|(tx_source_valid & tx_grant) && tx_room),
        .room(tx_room),
        .out_data(tx_bus_data),
        .out_valid(tx_bus_valid),
        .out_taken(tx_bus_taken)
    );

    // The chip holds a short USB packet back for up to 16 ms, so it is told to send once no
    // packet has followed the last one for 64 clocks
    reg [6:0] quiet;

    initial begin
        tx_grant = 0;
        tx_last = 0;
        flush = 0;
        quiet = 0;
    end

    always @(posedge clock) begin
        flush <= 0;
        if (tx_grant == 0) begin
            if (tx_want != 0) begin
                tx_grant <= 3'd1 << tx_next;
                tx_last <= tx_next;
            end
        end
        else if (|(tx_end & tx_grant))
            tx_grant <= 0;

        if (tx_grant != 0)
            quiet <= 7'd64;
        else if (quiet != 0) begin
            quiet <= quiet - 7'd1;
            flush <= quiet == 7'd1;
        end
    end

    // ---- Cart memory ----

    wire [3:0] mem_request, mem_write, mem_done;
    wire [24:0] mem_address [0:3];
    wire [15:0] mem_data [0:2];
    wire [15:0] mem_read_data;
    wire bridge_select, bridge_write, bridge_ack;
    wire [24:0] bridge_address;
    wire [15:0] bridge_data;
    wire [31:0] bridge_read_data;
    wire monitor_on, monitor_start;
    wire game_write_toggle;
    wire [24:1] game_write_address;
    wire [15:0] game_write_data;
    wire [1:0] game_write_strobes;

    mem_arbiter arbiter (
        .clock(clock),
        .request(mem_request),
        .write(mem_write),
        .address_0(mem_address[0]),
        .address_1(mem_address[1]),
        .address_2(mem_address[2]),
        .address_3(mem_address[3]),
        .data_0(mem_data[0]),
        .data_1(mem_data[1]),
        .data_2(mem_data[2]),
        .done(mem_done),
        .read_data(mem_read_data),
        .bridge_select(bridge_select),
        .bridge_write(bridge_write),
        .bridge_address(bridge_address),
        .bridge_data(bridge_data),
        .bridge_ack(bridge_ack),
        .bridge_read_data(bridge_read_data[15:0])
    );

    commands pc_commands (
        .clock(clock),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_taken(rx_taken),
        .tx_want(tx_want[0]),
        .tx_grant(tx_grant[0]),
        .tx_data(tx_source_data[0]),
        .tx_valid(tx_source_valid[0]),
        .tx_ready(tx_room),
        .tx_end(tx_end[0]),
        .mem_request(mem_request[0]),
        .mem_write(mem_write[0]),
        .mem_address(mem_address[0]),
        .mem_data(mem_data[0]),
        .mem_done(mem_done[0]),
        .mem_read_data(mem_read_data),
        .status(status),
        .cart_id(cart_id),
        .monitor_on(monitor_on),
        .monitor_start(monitor_start)
    );

    assign mem_write[3] = 1'b0;

    monitor ram_monitor (
        .clock(clock),
        .on(monitor_on),
        .start(monitor_start),
        .write_toggle(game_write_toggle),
        .write_address(game_write_address),
        .write_data(game_write_data),
        .write_strobes(game_write_strobes),
        .tx_want(tx_want[2]),
        .tx_grant(tx_grant[2]),
        .tx_data(tx_source_data[2]),
        .tx_valid(tx_source_valid[2]),
        .tx_ready(tx_room),
        .tx_end(tx_end[2]),
        .mem_request(mem_request[3]),
        .mem_address(mem_address[3]),
        .mem_done(mem_done[3]),
        .mem_read_data(mem_read_data)
    );

    stream saturn_stream (
        .clock(clock),
        .saturn_reset(saturn_reset),
        .restarts(restarts),
        .tx_want(tx_want[1]),
        .tx_grant(tx_grant[1]),
        .tx_data(tx_source_data[1]),
        .tx_valid(tx_source_valid[1]),
        .tx_ready(tx_room),
        .tx_end(tx_end[1]),
        .mem_request(mem_request[1]),
        .mem_write(mem_write[1]),
        .mem_address(mem_address[1]),
        .mem_data(mem_data[1]),
        .mem_done(mem_done[1]),
        .mem_read_data(mem_read_data)
    );

    // ---- The FPGA's CPU ----

    wire cpu_valid;
    wire [31:0] cpu_address, cpu_write_data;
    wire [3:0] cpu_write;
    wire [31:0] bridge_registers;
    wire bridge_registers_ready;

    wire select_memory = cpu_valid && (cpu_address[28:24] == 5'h00);
    wire select_registers = cpu_valid && (cpu_address[28:24] == 5'h01);
    wire select_io = cpu_valid && (cpu_address[28:24] == 5'h02);
    wire select_cart = cpu_valid && cpu_address[28];

    reg memory_ready, io_ready, registers_last;
    reg [31:0] memory_data, io_data;
    reg [31:0] memory [0:4095];

    initial begin
        $readmemh("rig_cpu.hex", memory);
        memory_ready = 0;
        io_ready = 0;
        registers_last = 0;
        memory_data = 0;
        io_data = 0;
    end

    always @(posedge clock) begin
        memory_ready <= select_memory && !memory_ready;
        if (select_memory) begin
            if (cpu_write[0])
                memory[cpu_address[13:2]][7:0] <= cpu_write_data[7:0];
            if (cpu_write[1])
                memory[cpu_address[13:2]][15:8] <= cpu_write_data[15:8];
            if (cpu_write[2])
                memory[cpu_address[13:2]][23:16] <= cpu_write_data[23:16];
            if (cpu_write[3])
                memory[cpu_address[13:2]][31:24] <= cpu_write_data[31:24];
        end
        memory_data <= memory[cpu_address[13:2]];

        io_ready <= select_io && !io_ready;
        io_data <= cpu_address[3] ? {16'd0, cart_id} : status;
        if (select_io && cpu_write[0] && (cpu_address[3:2] == 0))
            led <= cpu_write_data[5:0];

        registers_last <= select_registers;
    end

    assign mem_request[2] = select_cart && !mem_done[2];
    assign mem_write[2] = cpu_write[0];
    assign mem_address[2] = cpu_address[26:2];
    assign mem_data[2] = cpu_write_data[15:0];

    picorv32 #(
        .STACKADDR(32'h0000_4000),
        .PROGADDR_RESET(32'h0000_0000),
        .BARREL_SHIFTER(0),
        .COMPRESSED_ISA(0),
        .ENABLE_MUL(0),
        .ENABLE_DIV(0),
        .ENABLE_IRQ(0)
    ) cpu (
        .clk(clock),
        .resetn(running),
        .trap(),
        .mem_valid(cpu_valid),
        .mem_instr(),
        .mem_ready((select_memory && memory_ready) || (select_io && io_ready)
            || (select_cart && mem_done[2]) || (select_registers && bridge_registers_ready)),
        .mem_addr(cpu_address),
        .mem_wdata(cpu_write_data),
        .mem_wstrb(cpu_write),
        .mem_rdata(select_cart ? {16'd0, mem_read_data} : select_registers ? bridge_registers
            : select_io ? io_data : memory_data)
    );

    sdram_bridge bridge (
        .clock(clock),
        .sdram_clock(sdram_clock),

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
        .sdram2_clk(sdram2_clk),

        .wishbone_sdram_cyc_i(bridge_select),
        .wishbone_sdram_we_i(bridge_select && bridge_write),
        .wishbone_sdram_addr_i({1'b0, bridge_address}),
        .wishbone_sdram_data_i({16'd0, bridge_data}),
        .wishbone_sdram_stb_i(bridge_select),
        .wishbone_sdram_sel_i({4{bridge_select}}),
        .wishbone_sdram_stall_o(),
        .wishbone_sdram_ack_o(bridge_ack),
        .wishbone_sdram_data_o(bridge_read_data),

        .wishbone_regs_cyc_i(select_registers),
        .wishbone_regs_we_i(select_registers && cpu_write[0]),
        .wishbone_regs_addr_i(cpu_address[27:2]),
        .wishbone_regs_data_i(cpu_write_data),
        .wishbone_regs_stb_i({4{select_registers && !registers_last}}),
        .wishbone_regs_sel_i(select_registers),
        .wishbone_regs_stall_o(),
        .wishbone_regs_ack_o(bridge_registers_ready),
        .wishbone_regs_data_o(bridge_registers),

        .saturn_reset(saturn_reset),
        .reset(!running),
        .game_write_toggle(game_write_toggle),
        .game_write_address(game_write_address),
        .game_write_data(game_write_data),
        .game_write_strobes(game_write_strobes),
        .sdram_debug()
    );

endmodule
