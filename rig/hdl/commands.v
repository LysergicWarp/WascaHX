`include "timescale.v"

// The PC's commands, carried out in the order they arrive. None involves the Saturn.
//
// A command is 8 bytes, high byte first: what (1), a tag (1), a count (2), an address (4). A zero
// byte between commands is skipped, so 64 KB of zeros brings a PC that starts anew back in step.
//
//   1 ping            the reply holds the address field
//   2 write memory    count words follow. The reply says they are in memory.
//   3 read memory     count words come back, 512 bytes a packet at most
//   4 write register  4 bytes follow. The address is the register's number.
//   5 read register   the reply holds 4 bytes
//
// Registers: 0 the version, 1 the status (rig_core.v), 2 the cartridge ID, 3 the RAM cartridge's
// monitor (monitor.v), write only.
//
// A packet back is 4 bytes and its data: 80h + what (1), the tag (1), the data's size in bytes (2).
// FFh stands for a command that is not known.
//
// Memory addresses are the Saturn's: 02000000h and up for CS0, 04000000h and up for CS1.
module commands (
    input wire clock,

    input wire [7:0] rx_data,
    input wire rx_valid,
    output wire rx_taken,

    // want until grant, then the packet's bytes, then packet_end
    output wire tx_want,
    input wire tx_grant,
    output reg [7:0] tx_data,
    output reg tx_valid,
    input wire tx_ready,
    output wire tx_end,

    output wire mem_request,
    output wire mem_write,
    output wire [24:0] mem_address,
    output wire [15:0] mem_data,
    input wire mem_done,
    input wire [15:0] mem_read_data,

    input wire [31:0] status,
    output reg [15:0] cart_id,

    // Register 3: 1 starts the monitor (again), 0 stops it
    output reg monitor_on,
    output reg monitor_start
);

    localparam [31:0] VERSION = 32'h52494701; // "RIG", 1

    localparam [7:0]
        PING = 8'd1,
        WRITE = 8'd2,
        READ = 8'd3,
        WRITE_REGISTER = 8'd4,
        READ_REGISTER = 8'd5;

    localparam [3:0]
        IDLE = 4'd0,
        HEADER = 4'd1,
        DECIDE = 4'd2,
        WRITE_LOW = 4'd3,
        WRITE_HIGH = 4'd4,
        WRITE_WORD = 4'd5,
        VALUE = 4'd6,
        SET_REGISTER = 4'd7,
        REPLY = 4'd8,
        REPLY_HEADER = 4'd9,
        REPLY_VALUE = 4'd10,
        REPLY_BLOCK = 4'd11,
        REPLY_END = 4'd12;

    reg [3:0] state;
    reg [7:0] what, tag;
    reg [15:0] count;
    reg [31:0] address;
    reg [31:0] value;
    reg [15:0] word;
    reg [2:0] index;
    reg [7:0] reply;
    reg [15:0] reply_size;
    reg from_memory;

    initial begin
        state = IDLE;
        what = 0;
        tag = 0;
        count = 0;
        address = 0;
        value = 0;
        word = 0;
        index = 0;
        reply = 0;
        reply_size = 0;
        from_memory = 0;
        cart_id = 16'hffff;
        monitor_on = 0;
        monitor_start = 0;
    end

    wire [24:0] word_address = {address[26], address[24:1]};
    wire [15:0] chunk = (count > 16'd256) ? 16'd256 : count;

    wire block_start = (state == REPLY) && tx_grant && from_memory;
    wire block_busy, block_request, block_valid;
    wire [24:0] block_address;
    wire [7:0] block_data;

    block_reader reader (
        .clock(clock),
        .start(block_start),
        .address(word_address),
        .words(chunk),
        .busy(block_busy),
        .mem_request(block_request),
        .mem_address(block_address),
        .mem_done(mem_done && (state != WRITE_WORD)),
        .mem_data(mem_read_data),
        .data(block_data),
        .valid(block_valid),
        .ready((state == REPLY_BLOCK) && tx_ready)
    );

    assign mem_write = state == WRITE_WORD;
    assign mem_request = mem_write || block_request;
    assign mem_address = mem_write ? word_address : block_address;
    assign mem_data = word;

    assign rx_taken = (state == IDLE) || (state == HEADER) || (state == WRITE_LOW)
        || (state == WRITE_HIGH) || (state == VALUE);
    assign tx_want = state == REPLY;
    assign tx_end = state == REPLY_END;

    always @* begin
        tx_valid = 0;
        tx_data = 8'd0;
        case (state)
            REPLY_HEADER: begin
                tx_valid = 1'b1;
                case (index[1:0])
                    2'd0: tx_data = reply;
                    2'd1: tx_data = tag;
                    2'd2: tx_data = reply_size[15:8];
                    default: tx_data = reply_size[7:0];
                endcase
            end
            REPLY_VALUE: begin
                tx_valid = 1'b1;
                tx_data = value[31:24];
            end
            REPLY_BLOCK: begin
                tx_valid = block_valid;
                tx_data = block_data;
            end
            default: ;
        endcase
    end

    always @(posedge clock) begin
        monitor_start <= 0;
        case (state)
            IDLE:
                if (rx_valid && (rx_data != 0)) begin
                    what <= rx_data;
                    index <= 0;
                    state <= HEADER;
                end

            HEADER:
                if (rx_valid) begin
                    {tag, count, address} <= {count, address, rx_data};
                    index <= index + 3'd1;
                    if (index == 3'd6)
                        state <= DECIDE;
                end

            DECIDE: begin
                index <= 0;
                reply <= {1'b1, what[6:0]};
                reply_size <= 0;
                from_memory <= 0;
                state <= REPLY;
                case (what)
                    PING: begin
                        value <= address;
                        reply_size <= 16'd4;
                    end
                    WRITE:
                        if (count != 0)
                            state <= WRITE_LOW;
                    READ: begin
                        from_memory <= 1'b1;
                        reply_size <= {chunk[14:0], 1'b0};
                    end
                    WRITE_REGISTER:
                        state <= VALUE;
                    READ_REGISTER: begin
                        reply_size <= 16'd4;
                        case (address[1:0])
                            2'd0: value <= VERSION;
                            2'd1: value <= status;
                            default: value <= {16'd0, cart_id};
                        endcase
                    end
                    default:
                        reply <= 8'hff;
                endcase
            end

            // The byte at the even address is the word's low half in the SDRAM
            WRITE_LOW:
                if (rx_valid) begin
                    word[7:0] <= rx_data;
                    state <= WRITE_HIGH;
                end

            WRITE_HIGH:
                if (rx_valid) begin
                    word[15:8] <= rx_data;
                    state <= WRITE_WORD;
                end

            WRITE_WORD:
                if (mem_done) begin
                    address <= address + 32'd2;
                    count <= count - 16'd1;
                    state <= (count == 16'd1) ? REPLY : WRITE_LOW;
                end

            VALUE:
                if (rx_valid) begin
                    value <= {value[23:0], rx_data};
                    index <= index + 3'd1;
                    if (index == 3'd3)
                        state <= SET_REGISTER;
                end

            SET_REGISTER: begin
                if (address[1:0] == 2'd2)
                    cart_id <= value[15:0];
                if (address[1:0] == 2'd3) begin
                    monitor_on <= value[0];
                    monitor_start <= value[0];
                end
                index <= 0;
                state <= REPLY;
            end

            REPLY:
                if (tx_grant) begin
                    index <= 0;
                    state <= REPLY_HEADER;
                end

            REPLY_HEADER:
                if (tx_ready) begin
                    index <= index + 3'd1;
                    if (index == 3'd3) begin
                        index <= 0;
                        state <= (reply_size == 0) ? REPLY_END : from_memory ? REPLY_BLOCK : REPLY_VALUE;
                    end
                end

            REPLY_VALUE:
                if (tx_ready) begin
                    value <= {value[23:0], 8'd0};
                    index <= index + 3'd1;
                    if (index == 3'd3)
                        state <= REPLY_END;
                end

            REPLY_BLOCK:
                if (!block_busy) begin
                    address <= address + {15'd0, chunk, 1'b0};
                    count <= count - chunk;
                    state <= REPLY_END;
                end

            // A long read goes on in packets of its own, and the stream may have one in between
            REPLY_END:
                if (from_memory && (count != 0)) begin
                    reply_size <= {chunk[14:0], 1'b0};
                    state <= REPLY;
                end
                else
                    state <= IDLE;

            default:
                state <= IDLE;
        endcase
    end

endmodule
