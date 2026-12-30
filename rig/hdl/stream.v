`include "timescale.v"

// Sends on what the Saturn puts in the ring in cart memory, and tells the PC about each restart.
//
// The ring is 256 KB, counted in units of 4 bytes by two 16-bit indexes ahead of it: the Saturn
// writes the first after its data, this writes the second once the data has left (rig.h). What the
// data means is between the Saturn and the PC.
//
// Packets are the commands' (commands.v): 90h with ring data, 512 bytes at most, and 91h with the
// count of restarts so far, 2 bytes. Both have a tag of 0.
module stream (
    input wire clock,

    // SYSRES is low, and the restarts counted
    input wire saturn_reset,
    input wire [15:0] restarts,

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
    input wire [15:0] mem_read_data
);

    localparam [24:0]
        WRITE_INDEX = 25'h0f80000,  // 23F00000h
        READ_INDEX = 25'h0f80001,
        RING = 25'h0fa0000;         // 23F40000h

    // Clocks between two looks at an empty ring, 20 us
    localparam [9:0] PAUSE = 10'd1000;

    localparam [3:0]
        CLEAR_WRITE = 4'd0,
        CLEAR_READ = 4'd1,
        WAIT = 4'd2,
        LOOK = 4'd3,
        SIZE = 4'd4,
        CHUNK = 4'd5,
        SEND = 4'd6,
        SEND_HEADER = 4'd7,
        SEND_RESTART = 4'd8,
        SEND_BLOCK = 4'd9,
        SEND_END = 4'd10,
        FREE = 4'd11;

    reg [3:0] state;
    reg [9:0] pause;
    reg [15:0] write_index, read_index;
    reg [15:0] waiting;
    reg [7:0] units;    // in the chunk, 128 at most
    reg [1:0] index;
    reg restart_packet;
    reg restart_wanted;
    reg reset_last;

    initial begin
        state = CLEAR_WRITE;
        pause = 0;
        write_index = 0;
        read_index = 0;
        waiting = 0;
        units = 0;
        index = 0;
        restart_packet = 0;
        restart_wanted = 0;
        reset_last = 0;
    end

    wire [15:0] size = restart_packet ? 16'd2 : {6'd0, units, 2'd0};

    // The SDRAM's words hold the byte at the even address in their low half
    wire [15:0] read_swapped = {mem_read_data[7:0], mem_read_data[15:8]};

    wire block_busy, block_request, block_valid;
    wire [24:0] block_address;
    wire [7:0] block_data;

    block_reader reader (
        .clock(clock),
        .start((state == SEND) && tx_grant && !restart_packet),
        .address(RING + {8'd0, read_index, 1'b0}),
        .words({7'd0, units, 1'b0}),
        .busy(block_busy),
        .mem_request(block_request),
        .mem_address(block_address),
        .mem_done(mem_done && ((state == SEND_HEADER) || (state == SEND_BLOCK))),
        .mem_data(mem_read_data),
        .data(block_data),
        .valid(block_valid),
        .ready((state == SEND_BLOCK) && tx_ready)
    );

    assign mem_write = (state == CLEAR_WRITE) || (state == CLEAR_READ) || (state == FREE);
    assign mem_request = mem_write || (state == LOOK) || block_request;
    assign mem_address = ((state == CLEAR_WRITE) || (state == LOOK)) ? WRITE_INDEX
        : ((state == CLEAR_READ) || (state == FREE)) ? READ_INDEX : block_address;
    assign mem_data = (state == FREE) ? {read_index[7:0], read_index[15:8]} : 16'd0;

    assign tx_want = state == SEND;
    assign tx_end = state == SEND_END;

    always @* begin
        tx_valid = 0;
        tx_data = 8'd0;
        case (state)
            SEND_HEADER: begin
                tx_valid = 1'b1;
                case (index)
                    2'd0: tx_data = restart_packet ? 8'h91 : 8'h90;
                    2'd1: tx_data = 8'd0;
                    2'd2: tx_data = size[15:8];
                    default: tx_data = size[7:0];
                endcase
            end
            SEND_RESTART: begin
                tx_valid = 1'b1;
                tx_data = index[0] ? restarts[7:0] : restarts[15:8];
            end
            SEND_BLOCK: begin
                tx_valid = block_valid;
                tx_data = block_data;
            end
            default: ;
        endcase
    end

    always @(posedge clock) begin
        reset_last <= saturn_reset;
        if (saturn_reset && !reset_last)
            restart_wanted <= 1'b1;

        case (state)
            // The Saturn's program starts on an empty ring
            CLEAR_WRITE:
                if (mem_done)
                    state <= CLEAR_READ;

            CLEAR_READ:
                if (mem_done) begin
                    read_index <= 0;
                    pause <= PAUSE;
                    state <= restart_packet ? SEND : WAIT;
                end

            WAIT: begin
                pause <= pause - 10'd1;
                if (restart_wanted) begin
                    restart_wanted <= 0;
                    restart_packet <= 1'b1;
                    state <= CLEAR_WRITE;
                end
                else if ((pause == 0) && !saturn_reset)
                    state <= LOOK;
            end

            LOOK:
                if (mem_done) begin
                    write_index <= read_swapped;
                    state <= SIZE;
                end

            SIZE: begin
                waiting <= write_index - read_index;
                state <= CHUNK;
            end

            // Up to 128 units, and not past the ring's end
            CHUNK: begin
                pause <= PAUSE;
                if (waiting == 0)
                    state <= WAIT;
                else begin
                    units <= ((waiting > 16'd128) ? 8'd128 : waiting[7:0]);
                    if ((read_index[15:7] == 9'h1ff) && (waiting > {9'd0, 7'd0 - read_index[6:0]})
                        && (read_index[6:0] != 0))
                        units <= {1'b0, 7'd0 - read_index[6:0]};
                    state <= SEND;
                end
            end

            SEND:
                if (tx_grant) begin
                    index <= 0;
                    state <= SEND_HEADER;
                end

            SEND_HEADER:
                if (tx_ready) begin
                    index <= index + 2'd1;
                    if (index == 2'd3)
                        state <= restart_packet ? SEND_RESTART : SEND_BLOCK;
                end

            SEND_RESTART:
                if (tx_ready) begin
                    index <= index + 2'd1;
                    if (index[0])
                        state <= SEND_END;
                end

            SEND_BLOCK:
                if (!block_busy) begin
                    read_index <= read_index + {8'd0, units};
                    state <= SEND_END;
                end

            SEND_END: begin
                restart_packet <= 0;
                pause <= PAUSE;
                state <= restart_packet ? WAIT : FREE;
            end

            // Looks again at once: more may have come meanwhile
            FREE:
                if (mem_done)
                    state <= (restart_wanted || saturn_reset) ? WAIT : LOOK;

            default:
                state <= WAIT;
        endcase
    end

endmodule
