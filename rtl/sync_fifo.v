// =============================================================================
// sync_fifo : single-clock packet queue with a registered read response.
// Contract: power-of-two DEPTH >= 4; no fall-through or write into a full FIFO.
// Simultaneous accepted read/write keeps occupancy unchanged. Data is unreset.
// Reference: docs/architecture_specification.md, sections 4 and 6.3.
// =============================================================================
`include "bridge_defs.vh"
module sync_fifo #(
    parameter DATA_WIDTH = `BRIDGE_PACKET_WIDTH,
    parameter DEPTH = `BRIDGE_TX_FIFO_DEPTH
) (
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  wr_en,
    input  wire                  rd_en,
    input  wire [DATA_WIDTH-1:0] wr_data,
    output wire                  wr_full,
    output wire                  rd_empty,
    output reg                   rd_valid,
    output reg  [DATA_WIDTH-1:0] rd_data
);
    localparam ADDR_WIDTH = $clog2(DEPTH);
    localparam [ADDR_WIDTH:0] FIFO_CAPACITY = {1'b1, {ADDR_WIDTH{1'b0}}};
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];
    reg [ADDR_WIDTH-1:0] wr_ptr, rd_ptr;
    reg [ADDR_WIDTH:0] count;
    wire write_fire;
    wire read_fire;

    assign wr_full = (count == FIFO_CAPACITY);
    assign rd_empty = (count == {(ADDR_WIDTH+1){1'b0}});
    assign write_fire = rst_n && wr_en && !wr_full;
    assign read_fire = rst_n && rd_en && !rd_empty;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= {ADDR_WIDTH{1'b0}};
            rd_ptr <= {ADDR_WIDTH{1'b0}};
            count <= {(ADDR_WIDTH+1){1'b0}};
            rd_valid <= 1'b0;
        end else begin
            if (write_fire)
                wr_ptr <= wr_ptr + {{(ADDR_WIDTH-1){1'b0}}, 1'b1};
            if (read_fire)
                rd_ptr <= rd_ptr + {{(ADDR_WIDTH-1){1'b0}}, 1'b1};
            case ({write_fire, read_fire})
                2'b10: count <= count + {{ADDR_WIDTH{1'b0}}, 1'b1};
                2'b01: count <= count - {{ADDR_WIDTH{1'b0}}, 1'b1};
                default: count <= count;
            endcase
            rd_valid <= read_fire;
        end
    end
    always @(posedge clk) begin
        if (write_fire)
            mem[wr_ptr] <= wr_data;
    end
    always @(posedge clk) begin
        if (read_fire)
            rd_data <= mem[rd_ptr];
    end
endmodule
