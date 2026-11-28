// =============================================================================
// rx_assembler : read five marked bytes and retain word40[39:3].
// Contract: FIFO read responses have one-cycle latency; output valid holds.
// A new SOF abandons any partial frame. No read is issued when the fifth byte
// publishes a packet, reserving the single completed-packet holding register.
// Reference: docs/architecture_specification.md, sections 4 and 5.2.
// =============================================================================
`include "bridge_defs.vh"
module rx_assembler (
    input  wire                          clk,
    input  wire                          rst_n,
    input  wire                          fifo_empty,
    input  wire                          fifo_rd_valid,
    input  wire                          out_ready,
    input  wire [`BRIDGE_RX_ENTRY_WIDTH-1:0] fifo_rd_data,
    output wire                          fifo_rd_en,
    output reg                           out_valid,
    output reg  [`BRIDGE_PARAM_WIDTH-1:0]    out_data
);
    localparam [2:0] LAST_BYTE_INDEX = 3'd4;

    reg [2:0] byte_count;
    reg [31:0] prefix;
    wire sof;
    wire eof;
    wire complete;

    assign sof = fifo_rd_data[9];
    assign eof = fifo_rd_data[8];
    // The fifth byte supplies bits [7:3]; the lower three bits are padding.
    assign complete = fifo_rd_valid && !sof && eof &&
                         (byte_count == LAST_BYTE_INDEX);
    assign fifo_rd_en = rst_n && !fifo_empty && !out_valid && !complete;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            byte_count <= 3'd0;
            out_valid <= 1'b0;
        end else begin
            if (complete)
                out_valid <= 1'b1;
            else if (out_valid && out_ready)
                out_valid <= 1'b0;
            if (fifo_rd_valid) begin
                if (sof)
                    byte_count <= eof ? 3'd0 : 3'd1;
                else if (byte_count != 3'd0) begin
                    if (eof || (byte_count == LAST_BYTE_INDEX))
                        byte_count <= 3'd0;
                    else
                        byte_count <= byte_count + 3'd1;
                end
            end
        end
    end
    always @(posedge clk) begin
        if (rst_n && fifo_rd_valid) begin
            if (sof)
                prefix <= {24'b0, fifo_rd_data[7:0]};
            else if ((byte_count != 3'd0) &&
                     (byte_count < LAST_BYTE_INDEX))
                prefix <= {prefix[23:0], fifo_rd_data[7:0]};
            if (complete)
                out_data <= {prefix, fifo_rd_data[7:3]};
        end
    end
endmodule
