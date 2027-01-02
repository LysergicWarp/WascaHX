`include "timescale.v"

// The bus to the FT2232H's channel A in asynchronous 245 FIFO mode, at 48.33 MHz. Timing is the
// datasheet's (FT_000061 v2.6, Table 4.2): strobes of 30 ns at least, data 14 ns after RD#
// falls, RXF# and TXE# answering a strobe within 14 ns and then staying high for 49 ns at least.
//
// Reads and writes take turns when both wait, so neither direction holds the other up.
module usb_fifo (
    input wire clock,

    inout wire [7:0] usb_data,
    input wire usb_rxf_n,
    input wire usb_txe_n,
    output reg usb_rd_n,
    output reg usb_wr_n,
    output reg usb_siwu_n,

    // From the PC. rx_room says a byte can be taken.
    output reg [7:0] rx_data,
    output reg rx_valid,
    input wire rx_room,

    // To the PC
    input wire [7:0] tx_data,
    input wire tx_valid,
    output reg tx_taken,

    // Send what the chip holds now, once tx_valid is low
    input wire flush
);

    localparam [2:0]
        IDLE = 3'd0,
        READ = 3'd1,
        READ_END = 3'd2,
        WRITE = 3'd3,
        WRITE_LOW = 3'd4,
        WRITE_END = 3'd5,
        FLUSH = 3'd6;

    reg [2:0] state;
    reg [7:0] data_out;
    reg data_drive;
    reg rxf_1, rxf_2, txe_1, txe_2;
    // Clocks until RXF# and TXE# can be trusted again after a strobe
    reg [2:0] rx_settle, tx_settle;
    reg read_last;
    reg flush_wanted;
    reg [3:0] flush_count;

    initial begin
        usb_rd_n = 1'b1;
        usb_wr_n = 1'b1;
        usb_siwu_n = 1'b1;
        rx_data = 0;
        rx_valid = 0;
        tx_taken = 0;
        state = IDLE;
        data_out = 0;
        data_drive = 0;
        rxf_1 = 1'b1;
        rxf_2 = 1'b1;
        txe_1 = 1'b1;
        txe_2 = 1'b1;
        rx_settle = 0;
        tx_settle = 0;
        read_last = 0;
        flush_wanted = 0;
        flush_count = 0;
    end

    assign usb_data = data_drive ? data_out : 8'bz;

    // The chip drives the bus as soon as RD# falls, so not while the last write's data is on it
    wire can_read = !rxf_2 && (rx_settle == 0) && rx_room && !data_drive;
    wire can_write = !txe_2 && (tx_settle == 0) && tx_valid;

    always @(posedge clock) begin
        rxf_1 <= usb_rxf_n;
        rxf_2 <= rxf_1;
        txe_1 <= usb_txe_n;
        txe_2 <= txe_1;

        rx_valid <= 0;
        tx_taken <= 0;
        if (rx_settle != 0)
            rx_settle <= rx_settle - 3'd1;
        if (tx_settle != 0)
            tx_settle <= tx_settle - 3'd1;
        if (flush)
            flush_wanted <= 1'b1;

        case (state)
            IDLE: begin
                data_drive <= 0;
                if (can_read && !(can_write && read_last)) begin
                    usb_rd_n <= 0;
                    read_last <= 1'b1;
                    state <= READ;
                end
                else if (can_write) begin
                    data_out <= tx_data;
                    data_drive <= 1'b1;
                    tx_taken <= 1'b1;
                    read_last <= 0;
                    state <= WRITE;
                end
                else if (flush_wanted && !tx_valid) begin
                    usb_siwu_n <= 0;
                    flush_wanted <= 0;
                    flush_count <= 4'd15;
                    state <= FLUSH;
                end
            end

            READ:
                state <= READ_END;

            READ_END: begin
                rx_data <= usb_data;
                rx_valid <= 1'b1;
                usb_rd_n <= 1'b1;
                rx_settle <= 3'd3;
                state <= IDLE;
            end

            WRITE: begin
                usb_wr_n <= 0;
                tx_settle <= 3'd4;
                state <= WRITE_LOW;
            end

            WRITE_LOW:
                state <= WRITE_END;

            // The data stays for one clock after WR# rises
            WRITE_END: begin
                usb_wr_n <= 1'b1;
                state <= IDLE;
            end

            FLUSH: begin
                flush_count <= flush_count - 4'd1;
                if (flush_count == 0) begin
                    usb_siwu_n <= 1'b1;
                    state <= IDLE;
                end
            end

            default:
                state <= IDLE;
        endcase
    end

endmodule
