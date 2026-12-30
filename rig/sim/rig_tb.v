`timescale 1ns / 1ps

// The gateware between a PC on USB and a Saturn on the A-Bus.
//
// Without arguments the Saturn is world.cpp's: it runs the start-up program and what the PC pushes.
// +beetle=CORE puts Beetle Saturn in its place, +pause=auto|boot|never says when Beetle may go on
// without this (world.cpp).
// +stress=N replaces it with N accesses in the 4 MB RAM cartridge's range, CS low for +cs ns
// (150 by default), while the PC moves data both ways without a pause, or none with +quiet.
// +seed=N gives another run.
module rig_tb;

    reg clk_25 = 0;
    always #20 clk_25 = ~clk_25;

    // The PC's hold on SYSRES, the SMPC's, and the slot's line
    reg saturn_reset_n = 0;
    reg sysres = 0;
    wire saturn_line = saturn_reset_n && !sysres;
    reg stall = 0;
    reg finish = 0;
    integer stress = 0;
    integer cs_low = 150;
    integer script = 0; // of the PC: 0 the functions one by one, 1 all the traffic it can, 2 nothing

    wire [7:0] usb_data;
    wire usb_rxf_n, usb_txe_n, usb_rd_n, usb_wr_n, usb_siwu_n;

    reg [24:1] abus_address = 0;
    reg [2:0] abus_chipselect = 3'b111;
    reg abus_read = 1'b1;
    reg [1:0] abus_write = 2'b11;
    reg [15:0] abus_out = 0;
    reg abus_drive = 0;
    wire [15:0] abus_data = abus_drive ? abus_out : 16'bz;
    wire abus_direction;

    wire [12:0] a1, a2;
    wire [1:0] ba1, ba2, dqm1, dqm2;
    wire cas1, cas2, cke1, cke2, cs1, cs2, ras1, ras2, we1, we2, ck1, ck2;
    wire [15:0] dq1, dq2;

    rig_top uut (
        .clk_25(clk_25),
        .led(),
        .saturn_reset_n(saturn_line),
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
        .abus_interrupt(),
        .abus_direction(abus_direction),
        .abus_interrupt_disable_out(),
        .abus_buffers_enable(),
        .sdram_addr(a1), .sdram_ba(ba1), .sdram_cas_n(cas1), .sdram_cke(cke1), .sdram_cs_n(cs1),
        .sdram_dq(dq1), .sdram_dqm(dqm1), .sdram_ras_n(ras1), .sdram_we_n(we1), .sdram_clk(ck1),
        .sdram2_addr(a2), .sdram2_ba(ba2), .sdram2_cas_n(cas2), .sdram2_cke(cke2), .sdram2_cs_n(cs2),
        .sdram2_dq(dq2), .sdram2_dqm(dqm2), .sdram2_ras_n(ras2), .sdram2_we_n(we2), .sdram2_clk(ck2),
        .ssel(), .i2s_bclk(), .i2s_lrclk(), .i2s_dout()
    );

    // The way to the memory chips. Wasca's bridge samples CS0's chip a clock after CS1's, found on
    // the board, where that chip then takes a command a clock later: its clock comes 6 ns after the
    // FPGA's own here, and the commands behind that edge. CS1's chip has the 1.2 ns of Wasca's test
    // bench. The board's real delays are not known.
    reg ck1_late = 0, ck2_late = 0;
    always @(ck1) ck1_late <= #6.0 ck1;
    always @(ck2) ck2_late <= #1.2 ck2;

    wire [20:0] command_1 = {cs1, dqm1, cas1, ras1, ba1, a1, cke1};
    reg [20:0] command_1_late;
    reg we1_late;
    always @(command_1) command_1_late <= #7.5 command_1;
    always @(we1) we1_late <= #7.5 we1;

    // Times of the board's W9825G6KH-6 (Winbond, revision A04, p. 15). tMRD counts clocks.
    defparam sdram_1.tAC = 5.0, sdram_1.tHZ = 5.0, sdram_1.tOH = 3.0, sdram_1.tMRD = 2.0,
        sdram_1.tRAS = 42.0, sdram_1.tRC = 60.0, sdram_1.tRCD = 15.0, sdram_1.tRP = 15.0, sdram_1.tRRD = 13.0;
    defparam sdram_2.tAC = 5.0, sdram_2.tHZ = 5.0, sdram_2.tOH = 3.0, sdram_2.tMRD = 2.0,
        sdram_2.tRAS = 42.0, sdram_2.tRC = 60.0, sdram_2.tRCD = 15.0, sdram_2.tRP = 15.0, sdram_2.tRRD = 13.0;

    mt48lc16m16a2 sdram_1 (.Clk(ck1_late), .Cs_n(command_1_late[20]), .Dqm(command_1_late[19:18]),
        .Cas_n(command_1_late[17]), .Ras_n(command_1_late[16]), .Ba(command_1_late[15:14]),
        .Addr(command_1_late[13:1]), .Dq(dq1), .Cke(command_1_late[0]), .We_n(we1_late));
    mt48lc16m16a2 sdram_2 (.Clk(ck2_late), .Cs_n(cs2), .Dqm(dqm2), .Cas_n(cas2), .Ras_n(ras2),
        .Ba(ba2), .Addr(a2), .Dq(dq2), .Cke(cke2), .We_n(we2));

    ft2232h chip (
        .data(usb_data),
        .rxf_n(usb_rxf_n),
        .txe_n(usb_txe_n),
        .rd_n(usb_rd_n),
        .wr_n(usb_wr_n),
        .siwu_n(usb_siwu_n),
        .stall(stall)
    );

    // ---- A-Bus. Signals in Wasca's test bench's order: address, strobe 10 ns later, CS 10 ns later ----

    integer reads = 0;
    real changed = 0, fell = 0, late = 0, slowest = 0;
    always @(abus_data) changed = $realtime;

    task bus_select(input [31:0] address);
        begin
            abus_address = address[24:1];
            #10;
        end
    endtask

    task bus_access(input [31:0] address, input integer low);
        begin
            #10 abus_chipselect = address[26] ? 3'b101 : 3'b110;
            fell = $realtime;
            #(low);
        end
    endtask

    task bus_read(input [31:0] address, input integer low, output [15:0] value);
        begin
            abus_drive = 0;
            bus_select(address);
            abus_read = 0;
            bus_access(address, low);
            value = abus_data;
            late = changed - fell;
            reads = reads + 1;
            if (late > slowest)
                slowest = late;
            abus_chipselect = 3'b111;
            #10 abus_read = 1'b1;
            #10;
        end
    endtask

    task bus_write(input [31:0] address, input integer low, input [15:0] value, input [1:0] strobes);
        begin
            abus_out = value;
            abus_drive = 1'b1;
            bus_select(address);
            abus_write = strobes;
            bus_access(address, low);
            abus_chipselect = 3'b111;
            #10 abus_write = 2'b11;
            #10 abus_drive = 0;
        end
    endtask

    // ---- The Saturn ----

    integer op, delay, waits;
    reg [31:0] address;
    reg [15:0] out_value, in_value;

    // The cartridge is idle once this long has gone by since it last had something to do. Then all
    // that is left is looks at memory that has not changed: the stream's at the ring every 20 us, and
    // the FPGA's CPU's at the start-up program's sign of life, about every 150 us.
    localparam real SETTLED = 300_000.0;
    realtime worked = 0;
    always @(negedge usb_rd_n or negedge usb_wr_n or saturn_line) worked = $realtime;
    always @(posedge uut.core.bridge_select) #0.1 if (uut.core.bridge_write) worked = $realtime;

    task saturn;
        begin
            in_value = 0;
            forever begin
                if (!saturn_reset_n) begin
                    wait (saturn_reset_n);
                    $saturn_reset;
                end
                $saturn_next(in_value, op, address, out_value, delay, waits,
                    !stall && ($realtime - worked > SETTLED));
                #(delay);
                if (saturn_reset_n)
                    case (op)
                        1: bus_read(address, 150 + (waits - 3) * 35, in_value);
                        2: bus_write(address, 150 + (waits - 3) * 35, out_value, 2'b00);
                        3: bus_write(address, 150 + (waits - 3) * 35, out_value, address[0] ? 2'b10 : 2'b01);
                        // SYSRES by the SMPC, far shorter than its 0.1 s
                        4: begin
                            sysres = 1'b1;
                            #2000 sysres = 0;
                        end
                        default: ;
                    endcase
                if ((op == 2) || (op == 3))
                    worked = $realtime;
            end
        end
    endtask

    // ---- A game on the RAM cartridge ----

    // What the memory does when the bridge has seen an access: 0 nothing, 1 a refresh, 2 our own
    // traffic, 3 other
    integer busy = 0;
    integer count [0:3], wrong [0:3];
    real most [0:3];
    always @(posedge uut.core.bridge.sdram_abus_pending)
        #0.1 busy = uut.core.bridge.sdram_mode[6] ? 0
            : (uut.core.bridge.sdram_mode[7] || uut.core.bridge.sdram_mode[8]) ? 1
            : (uut.core.bridge.sdram_mode[12] || uut.core.bridge.sdram_mode[13]
                || uut.core.bridge.sdram_mode[14]) ? 2 : 3;

    reg [15:0] shadow [0:4095];
    reg [11:0] slot;
    integer i, seed;

    // 4096 words over the whole 4 MB, in every bank and many rows
    function [31:0] place(input [11:0] n);
        place = 32'h02400000 + {10'd0, n[10:1], 1'b0, n[11], n[0], 8'd0, 1'b0} + {24'd0, n[7:1], 1'b0};
    endfunction

    task game;
        begin
            if (!$value$plusargs("seed=%d", seed))
                seed = 1;
            for (i = 0; i < 4; i = i + 1) begin
                count[i] = 0;
                wrong[i] = 0;
                most[i] = 0;
            end
            wait (saturn_reset_n);
            for (i = 0; i < 4096; i = i + 1) begin
                shadow[i] = $random(seed);
                bus_write(place(i), cs_low, shadow[i], 2'b00);
                #($urandom(seed) % 40);
            end
            for (i = 0; i < stress; i = i + 1) begin
                slot = $random(seed);
                if ($urandom(seed) % 4 == 0) begin
                    shadow[slot] = $random(seed);
                    bus_write(place(slot), cs_low, shadow[slot], 2'b00);
                end
                else begin
                    bus_read(place(slot), cs_low, in_value);
                    count[busy] = count[busy] + 1;
                    if (in_value !== shadow[slot]) begin
                        wrong[busy] = wrong[busy] + 1;
                        if (wrong[busy] < 4)
                            $display("wrong at %0.1f us, busy %0d: %h reads %h, not %h", $realtime / 1000.0, busy,
                                place(slot), in_value, shadow[slot]);
                    end
                    else if (late > most[busy])
                        most[busy] = late;
                end
                // From back to back up to a CPU's pace
                #($urandom(seed) % ((i & 1024) ? 700 : 40));
            end
            for (i = 0; i < 4; i = i + 1)
                $display("RESULT game reads, memory busy with %0d: %0d, wrong %0d, latest data %0.1f ns after CS",
                    i, count[i], wrong[i], most[i]);
            finish = 1'b1;
        end
    endtask

    reg asked = 0;

    initial begin
        if (!$value$plusargs("stress=%d", stress))
            stress = 0;
        if (!$value$plusargs("cs=%d", cs_low))
            cs_low = 150;
        if (stress != 0)
            script = $test$plusargs("quiet") ? 2 : 1;
        // The stream's part of the memory, never written by this Saturn
        for (i = 0; i < 65536; i = i + 1) begin
            sdram_1.Bank0[{13'h1f40, 9'h000} + i[14:0]] = 0;
            sdram_1.Bank1[{13'h1f40, 9'h000} + i[14:0]] = 0;
            sdram_1.Bank2[{13'h1f40, 9'h000} + i[14:0]] = 0;
            sdram_1.Bank3[{13'h1f40, 9'h000} + i[14:0]] = 0;
        end
        #100;
        if (stress != 0)
            game;
        else
            saturn;
    end

    // The PC's program gets a turn every 200 ns
    always #200 begin
        $host_tick(script, saturn_reset_n, stall, asked);
        if (asked || finish) begin
            $host_summary;
            if (stress == 0)
                $display("RESULT Saturn reads: %0d, latest data %0.1f ns after CS", reads, slowest);
            $display("RESULT USB chip: %0d timing errors, %0d flushes", chip.errors, chip.flushes);
            $finish;
        end
    end

endmodule
