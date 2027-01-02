`include "timescale.v"

// Keeps the PC's copy of a RAM cartridge's 4 MB (22400000h to 227FFFFFh) up to date while a game
// uses it.
//
// Each write of the game goes to the PC as it happens. They wait in a queue for USB. A write that
// finds the queue full is lost, and its block of 256 bytes is marked. Marked blocks are read from
// memory and sent whole. At the start every block is marked, so the PC can connect at any time.
//
// A block may only reach the PC behind the writes that were in the queue before it was read, or an
// older write would undo it there. So: the mark goes first, then the writes queued by then are
// sent, then the block is read and sent. A write lost after that marks the block again.
//
// Packets are the commands' (commands.v), with a tag of 0:
//   92h  writes, 5 bytes each: a zero bit, the two write strobes as on the bus (low is written, D15-8
//        first), address bits 21 to 1, then the data as on the bus
//   93h  a block: its number (2), its 256 bytes
module monitor #(
    parameter DEPTH_BITS = 14,              // of the queue, in writes
    parameter [13:0] LAST_MARKED = 14'h3fff // at the start, only the simulation has fewer
) (
    input wire clock,

    input wire on,
    input wire start,

    // From the bridge, in its clock (sdram_bridge.v)
    input wire write_toggle,
    input wire [24:1] write_address,
    input wire [15:0] write_data,
    input wire [1:0] write_strobes,

    output wire tx_want,
    input wire tx_grant,
    output reg [7:0] tx_data,
    output reg tx_valid,
    input wire tx_ready,
    output wire tx_end,

    output wire mem_request,
    output wire [24:0] mem_address,
    input wire mem_done,
    input wire [15:0] mem_read_data
);

    // ---- The queue ----

    reg toggle_1, toggle_2, toggle_3;
    reg arrived;
    reg [38:0] arrival; // strobes, address bits 21 to 1, data
    reg [38:0] queue [0:(1 << DEPTH_BITS) - 1];
    reg [38:0] head;
    reg [DEPTH_BITS:0] in_at, out_at;

    wire [DEPTH_BITS:0] used = in_at - out_at;
    wire full = used[DEPTH_BITS];
    wire lost = arrived && full;
    reg next_out;

    always @(posedge clock) begin
        toggle_1 <= write_toggle;
        toggle_2 <= toggle_1;
        toggle_3 <= toggle_2;
        arrived <= (toggle_2 != toggle_3) && on && (write_address[24:22] == 3'b001);
        if (toggle_2 != toggle_3)
            arrival <= {write_strobes, write_address[21:1], write_data};

        if (arrived && !full) begin
            queue[in_at[DEPTH_BITS - 1:0]] <= arrival;
            in_at <= in_at + 1'b1;
        end
        head <= queue[out_at[DEPTH_BITS - 1:0]];
        if (next_out)
            out_at <= out_at + 1'b1;
    end

    // ---- The marks ----

    localparam [2:0]
        LOOK = 3'd0,
        CLEAR = 3'd1,
        NOTE = 3'd2,
        PASS = 3'd3,
        READY = 3'd4;

    reg [2:0] repair;
    reg marks [0:16383];
    reg mark;               // of the block looked at a clock ago
    reg look_valid;
    reg [13:0] look_at, looked_at, block;
    reg marking;
    reg [13:0] mark_at;
    reg [DEPTH_BITS:0] behind;
    reg block_sent;

    wire clear = (repair == CLEAR) && !lost && !marking;

    wire [13:0] marks_address = lost ? arrival[36:23] : marking ? mark_at : block;

    always @(posedge clock) begin
        if (lost || marking || clear)
            marks[marks_address] <= !clear;
        mark <= marks[look_at];
    end

    always @(posedge clock) begin
        if (start) begin
            marking <= 1'b1;
            mark_at <= 0;
        end
        else if (marking && !lost) begin
            mark_at <= mark_at + 14'd1;
            marking <= mark_at != LAST_MARKED;
        end

        looked_at <= look_at;
        look_valid <= 0;
        case (repair)
            LOOK:
                if (look_valid && mark) begin
                    block <= looked_at;
                    look_at <= looked_at + 14'd1;
                    repair <= CLEAR;
                end
                else if (on && !marking) begin
                    look_at <= look_at + 14'd1;
                    look_valid <= 1'b1;
                end

            CLEAR:
                if (clear)
                    repair <= NOTE;

            NOTE: begin
                behind <= in_at;
                repair <= PASS;
            end

            PASS:
                if (out_at == behind)
                    repair <= READY;

            READY:
                if (block_sent)
                    repair <= LOOK;

            default:
                repair <= LOOK;
        endcase
    end

    // ---- The packets ----

    localparam [2:0]
        IDLE = 3'd0,
        WANT = 3'd1,
        HEADER = 3'd2,
        NUMBER = 3'd3,
        BLOCK = 3'd4,
        TAKE = 3'd5,
        WRITE = 3'd6,
        END = 3'd7;

    localparam [DEPTH_BITS:0] MOST = 102; // 510 bytes

    reg [2:0] state;
    reg sends_block;
    reg [6:0] left;
    reg [8:0] size;
    reg [2:0] index;
    reg [39:0] out;

    wire [6:0] batch = (used > MOST) ? MOST[6:0] : used[6:0];

    wire block_busy, block_valid;
    wire [7:0] block_data;

    block_reader reader (
        .clock(clock),
        .start((state == WANT) && tx_grant && sends_block),
        .address({4'b0001, block, 7'd0}),
        .words(16'd128),
        .busy(block_busy),
        .mem_request(mem_request),
        .mem_address(mem_address),
        .mem_done(mem_done),
        .mem_data(mem_read_data),
        .data(block_data),
        .valid(block_valid),
        .ready((state == BLOCK) && tx_ready)
    );

    assign tx_want = state == WANT;
    assign tx_end = state == END;

    always @* begin
        tx_valid = 0;
        tx_data = 8'd0;
        case (state)
            HEADER: begin
                tx_valid = 1'b1;
                case (index[1:0])
                    2'd0: tx_data = sends_block ? 8'h93 : 8'h92;
                    2'd1: tx_data = 8'd0;
                    2'd2: tx_data = {7'd0, size[8]};
                    default: tx_data = size[7:0];
                endcase
            end
            NUMBER: begin
                tx_valid = 1'b1;
                tx_data = index[0] ? block[7:0] : {2'd0, block[13:8]};
            end
            BLOCK: begin
                tx_valid = block_valid;
                tx_data = block_data;
            end
            WRITE: begin
                tx_valid = 1'b1;
                tx_data = out[39:32];
            end
            default: ;
        endcase
    end

    always @(posedge clock) begin
        next_out <= 0;
        block_sent <= 0;
        case (state)
            // Writes and blocks take turns when both wait
            IDLE:
                if ((repair == READY) && !block_sent && ((used == 0) || !sends_block)) begin
                    sends_block <= 1'b1;
                    size <= 9'd258;
                    state <= WANT;
                end
                else if (used != 0) begin
                    sends_block <= 0;
                    left <= batch;
                    size <= {batch, 2'd0} + {2'd0, batch};
                    state <= WANT;
                end

            WANT: begin
                index <= 0;
                if (tx_grant)
                    state <= HEADER;
            end

            HEADER:
                if (tx_ready) begin
                    index <= index + 3'd1;
                    if (index == 3'd3) begin
                        index <= 0;
                        state <= sends_block ? NUMBER : TAKE;
                    end
                end

            NUMBER:
                if (tx_ready) begin
                    index <= index + 3'd1;
                    if (index[0])
                        state <= BLOCK;
                end

            BLOCK:
                if (!block_busy) begin
                    block_sent <= 1'b1;
                    state <= END;
                end

            // head follows out_at two clocks after next_out, and a write takes five
            TAKE: begin
                out <= {1'b0, head};
                next_out <= 1'b1;
                index <= 0;
                state <= WRITE;
            end

            WRITE:
                if (tx_ready) begin
                    out <= {out[31:0], 8'd0};
                    index <= index + 3'd1;
                    if (index == 3'd4) begin
                        left <= left - 7'd1;
                        state <= (left == 7'd1) ? END : TAKE;
                    end
                end

            default:
                state <= IDLE;
        endcase
    end

    integer i;
    initial begin
        toggle_1 = 0;
        toggle_2 = 0;
        toggle_3 = 0;
        arrived = 0;
        arrival = 0;
        head = 0;
        in_at = 0;
        out_at = 0;
        next_out = 0;
        repair = LOOK;
        mark = 0;
        look_valid = 0;
        look_at = 0;
        looked_at = 0;
        block = 0;
        marking = 0;
        mark_at = 0;
        behind = 0;
        block_sent = 0;
        state = IDLE;
        sends_block = 0;
        left = 0;
        size = 0;
        index = 0;
        out = 0;
        for (i = 0; i < 16384; i = i + 1)
            marks[i] = 0;
    end

endmodule
