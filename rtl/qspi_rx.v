// =============================================================================
// qspi_rx : Mode-0 four-wire slave, ten 4-bit samples / five bytes per CS assertion.
// Contract: first 4-bit sample is MSB. FIFO entries are {sof,eof,byte[7:0]}.
// A failed byte write drops the remaining frame. CS only resets frame state.
// The fifth byte is written on edge ten, without an eleventh SCLK edge.
// Reference: docs/architecture_specification.md, section 5.
// =============================================================================
`include "bridge_defs.vh"
module qspi_rx (
    input  wire                          sclk,
    input  wire                          rst_n,
    input  wire                          cs_n,
    input  wire                          fifo_full,
    input  wire [3:0]                    data_in,
    output wire                          fifo_wr_en,
    output wire [`BRIDGE_RX_ENTRY_WIDTH-1:0] fifo_wr_data
);
    // One QSPI frame contains five bytes, received as ten 4-bit samples.
    localparam [3:0] FRAME_SAMPLE_COUNT = 4'd10;
    localparam [3:0] LAST_SAMPLE_INDEX = 4'd9;

    wire frame_rst_n;
    reg [3:0] sample_count;
    reg [3:0] upper_half_byte;
    reg drop_frame;
    wire sample_valid;
    wire frame_start;
    wire frame_end;
    wire [7:0] assembled_byte;

    assign frame_rst_n = rst_n && !cs_n;
    // sample_count is the number of 4-bit samples already present before
    // this edge. An odd count means the current sample completes one byte.
    assign sample_valid = frame_rst_n && !drop_frame &&
                          (sample_count < FRAME_SAMPLE_COUNT) && sample_count[0];
    assign fifo_wr_en = sample_valid && !fifo_full;
    assign frame_start = (sample_count == 4'd1);
    assign frame_end = (sample_count == LAST_SAMPLE_INDEX);
    assign assembled_byte = {upper_half_byte, data_in};
    assign fifo_wr_data = {frame_start, frame_end, assembled_byte};

    always @(posedge sclk or negedge frame_rst_n) begin
        if (!frame_rst_n) begin
            sample_count <= 4'd0;
            drop_frame <= 1'b0;
        end else begin
            if (sample_count < FRAME_SAMPLE_COUNT)
                sample_count <= sample_count + 4'd1;
            if (sample_valid && fifo_full)
                drop_frame <= 1'b1;
        end
    end
    always @(posedge sclk) begin
        // The upper 4 bits of each byte are held until the following SCLK edge.
        if (frame_rst_n && !sample_count[0] &&
            (sample_count < FRAME_SAMPLE_COUNT))
            upper_half_byte <= data_in;
    end
endmodule
