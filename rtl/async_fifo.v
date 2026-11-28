// =============================================================================
// async_fifo : dual-clock FIFO, registered read response, unreset storage.
// Contract: DEPTH is a power of two >= 4. Only !full writes / !empty reads commit.
// Read data and rd_valid are registered together on an accepted read edge.
// Gray pointers cross two synchronizer stages; full/empty are conservative.
// Reference: docs/architecture_specification.md, sections 4 and 8.1.
// =============================================================================
`include "bridge_defs.vh"
module async_fifo #(
    parameter DATA_WIDTH = `BRIDGE_RX_ENTRY_WIDTH,
    parameter DEPTH = `BRIDGE_RX_FIFO_DEPTH
) (
    input  wire                  wr_clk,
    input  wire                  wr_rst_n,
    input  wire                  rd_clk,
    input  wire                  rd_rst_n,
    input  wire                  wr_en,
    input  wire                  rd_en,
    input  wire [DATA_WIDTH-1:0] wr_data,
    output reg                   wr_full,
    output reg                   rd_empty,
    output reg                   rd_valid,
    output reg  [DATA_WIDTH-1:0] rd_data
);
    localparam ADDR_WIDTH = $clog2(DEPTH);
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];
    reg [ADDR_WIDTH:0] wr_bin, wr_gray;
    reg [ADDR_WIDTH:0] rd_bin, rd_gray;
    (* async_reg = "true" *) reg [ADDR_WIDTH:0] rd_gray_meta, rd_gray_sync;
    (* async_reg = "true" *) reg [ADDR_WIDTH:0] wr_gray_meta, wr_gray_sync;
    wire write_fire;
    wire read_fire;
    wire [ADDR_WIDTH:0] wr_bin_nxt, wr_gray_nxt;
    wire [ADDR_WIDTH:0] rd_bin_nxt, rd_gray_nxt;

    // A fire signal means that the request is accepted in its local clock
    // domain. Full/empty are conservative because the opposite pointer is
    // observed through two synchronizer stages.
    assign write_fire = wr_rst_n && wr_en && !wr_full;
    assign read_fire = rd_rst_n && rd_en && !rd_empty;
    assign wr_bin_nxt = wr_bin + {{ADDR_WIDTH{1'b0}}, write_fire};
    assign rd_bin_nxt = rd_bin + {{ADDR_WIDTH{1'b0}}, read_fire};
    assign wr_gray_nxt = (wr_bin_nxt >> 1) ^ wr_bin_nxt;
    assign rd_gray_nxt = (rd_bin_nxt >> 1) ^ rd_bin_nxt;

    always @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            rd_gray_meta <= {(ADDR_WIDTH+1){1'b0}};
            rd_gray_sync <= {(ADDR_WIDTH+1){1'b0}};
        end else begin
            rd_gray_meta <= rd_gray;
            rd_gray_sync <= rd_gray_meta;
        end
    end
    always @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            wr_gray_meta <= {(ADDR_WIDTH+1){1'b0}};
            wr_gray_sync <= {(ADDR_WIDTH+1){1'b0}};
        end else begin
            wr_gray_meta <= wr_gray;
            wr_gray_sync <= wr_gray_meta;
        end
    end
    always @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_bin <= {(ADDR_WIDTH+1){1'b0}};
            wr_gray <= {(ADDR_WIDTH+1){1'b0}};
            wr_full <= 1'b0;
        end else begin
            wr_bin <= wr_bin_nxt;
            wr_gray <= wr_gray_nxt;
            wr_full <= (wr_gray_nxt ==
                {~rd_gray_sync[ADDR_WIDTH:ADDR_WIDTH-1],
                  rd_gray_sync[ADDR_WIDTH-2:0]});
        end
    end
    always @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_bin <= {(ADDR_WIDTH+1){1'b0}};
            rd_gray <= {(ADDR_WIDTH+1){1'b0}};
            rd_empty <= 1'b1;
            rd_valid <= 1'b0;
        end else begin
            rd_bin <= rd_bin_nxt;
            rd_gray <= rd_gray_nxt;
            rd_empty <= (rd_gray_nxt == wr_gray_sync);
            rd_valid <= read_fire;
        end
    end
    always @(posedge wr_clk) begin
        if (write_fire)
            mem[wr_bin[ADDR_WIDTH-1:0]] <= wr_data;
    end
    always @(posedge rd_clk) begin
        if (read_fire)
            rd_data <= mem[rd_bin[ADDR_WIDTH-1:0]];
    end
endmodule
