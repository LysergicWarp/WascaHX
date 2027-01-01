`include "timescale.v"

// Four clients on the memory bridge's one Wishbone port: 0 the PC's commands, 1 the stream, 2 the
// FPGA's CPU, 3 the monitor. One 16-bit word at a time, in turn when more than one waits. The
// Saturn's own accesses do not pass here: the bridge puts them ahead of all of this.
//
// A client holds request, write, address and data until done, and may ask again from the clock
// after it. Addresses count words: bit 24 clear is CS0's memory, set is CS1's.
module mem_arbiter (
    input wire clock,

    input wire [3:0] request,
    input wire [3:0] write,
    input wire [24:0] address_0,
    input wire [24:0] address_1,
    input wire [24:0] address_2,
    input wire [24:0] address_3,
    input wire [15:0] data_0,
    input wire [15:0] data_1,
    input wire [15:0] data_2,
    output reg [3:0] done,
    output reg [15:0] read_data,

    // The bridge starts an access on the rising edge of select
    output reg bridge_select,
    output reg bridge_write,
    output reg [24:0] bridge_address,
    output reg [15:0] bridge_data,
    input wire bridge_ack,
    input wire [15:0] bridge_read_data
);

    localparam [1:0]
        IDLE = 2'd0,
        BUSY = 2'd1,
        GAP = 2'd2;

    reg [1:0] state;
    reg [1:0] owner;

    initial begin
        done = 0;
        read_data = 0;
        bridge_select = 0;
        bridge_write = 0;
        bridge_address = 0;
        bridge_data = 0;
        state = IDLE;
        owner = 2'd3;
    end

    // The client after the last owner comes first
    reg [1:0] next;
    always @* begin
        case (owner)
            2'd0: next = request[1] ? 2'd1 : request[2] ? 2'd2 : request[3] ? 2'd3 : 2'd0;
            2'd1: next = request[2] ? 2'd2 : request[3] ? 2'd3 : request[0] ? 2'd0 : 2'd1;
            2'd2: next = request[3] ? 2'd3 : request[0] ? 2'd0 : request[1] ? 2'd1 : 2'd2;
            default: next = request[0] ? 2'd0 : request[1] ? 2'd1 : request[2] ? 2'd2 : 2'd3;
        endcase
    end

    always @(posedge clock) begin
        done <= 0;
        case (state)
            IDLE:
                if (request != 0) begin
                    owner <= next;
                    bridge_select <= 1'b1;
                    bridge_write <= write[next];
                    case (next)
                        2'd0: begin
                            bridge_address <= address_0;
                            bridge_data <= data_0;
                        end
                        2'd1: begin
                            bridge_address <= address_1;
                            bridge_data <= data_1;
                        end
                        2'd2: begin
                            bridge_address <= address_2;
                            bridge_data <= data_2;
                        end
                        default: bridge_address <= address_3; // reads only
                    endcase
                    state <= BUSY;
                end

            BUSY:
                if (bridge_ack) begin
                    bridge_select <= 0;
                    read_data <= bridge_read_data;
                    done[owner] <= 1'b1;
                    state <= GAP;
                end

            default:
                state <= IDLE;
        endcase
    end

endmodule
