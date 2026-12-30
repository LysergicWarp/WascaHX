`timescale 1ns / 1ps

// The FT2232H's channel A in asynchronous 245 FIFO mode, with the slowest answers its datasheet
// allows (FT_000061 v2.6, Table 4.2), and a check of what it asks of the other side. The PC's end
// is in world.cpp.
module ft2232h (
    inout wire [7:0] data,
    output reg rxf_n,
    output reg txe_n,
    input wire rd_n,
    input wire wr_n,
    input wire siwu_n,
    input wire stall
);

    integer errors = 0;
    integer flushes = 0;
    reg [7:0] out;
    reg drive;
    reg valid;
    reg [7:0] next, taken;
    realtime data_changed, rd_fell, wr_fell, siwu_fell;

    assign data = drive ? out : 8'bz;

    task fault(input [8 * 40 - 1:0] text);
        begin
            errors = errors + 1;
            if (errors < 20)
                $display("USB ERROR at %0.1f us: %0s", $realtime / 1000.0, text);
        end
    endtask

    always @(data) data_changed = $realtime;

    // To the FPGA
    initial begin
        rxf_n = 1'b1;
        drive = 0;
        out = 0;
        forever begin
            $host_next(valid, next);
            if (!valid)
                #50;
            else begin
                rxf_n = 0;
                if (rd_n !== 1'b1)
                    fault("RD# low before RXF#");
                @(negedge rd_n);
                rd_fell = $realtime;
                #1 drive = 1'b1;
                out = 8'hxx;
                #13 out = next;
                #1 if (data !== next)
                    fault("the bus is driven from both sides");
                @(posedge rd_n);
                if ($realtime - rd_fell < 30.0)
                    fault("RD# shorter than 30 ns");
                #1 out = 8'hxx;
                #13 drive = 0;
                rxf_n = 1'b1;
                #49;
            end
        end
    end

    always @(negedge rd_n) if (rxf_n !== 1'b0) fault("RD# with nothing to read");

    // To the PC
    initial begin
        txe_n = 1'b1;
        #100;
        forever begin
            while (stall) #50;
            txe_n = 0;
            @(negedge wr_n);
            wr_fell = $realtime;
            taken = data;
            if ($realtime - data_changed < 5.0)
                fault("data later than 5 ns ahead of WR#");
            if (^data === 1'bx)
                fault("WR# with no data on the bus");
            #14 txe_n = 1'b1;
            @(posedge wr_n);
            if ($realtime - wr_fell < 30.0)
                fault("WR# shorter than 30 ns");
            #5 if (data !== taken)
                fault("data gone within 5 ns of WR#");
            $host_take(taken);
            #30;
        end
    end

    always @(negedge wr_n) if (txe_n !== 1'b0) fault("WR# with no room");

    always @(negedge siwu_n) begin
        flushes = flushes + 1;
        siwu_fell = $realtime;
    end

endmodule
