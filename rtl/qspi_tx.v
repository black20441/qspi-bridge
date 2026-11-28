// =============================================================================
// qspi_tx : Mode-0 master, seven 4-bit transfers per 28-bit packet.
// Contract: synchronous FIFO response; a complete packet is held before CS low.
// Positive edges control packet/index; negative edges launch data and gate the
// forwarded clk. Same-clock half-cycle paths require STA, not CDC exemptions.
// Reference: docs/architecture_specification.md, section 7.
// =============================================================================
`include "bridge_defs.vh"
module qspi_tx (
    input  wire                        clk,
    input  wire                        rst_n,
    input  wire                        fifo_empty,
    input  wire                        fifo_rd_valid,
    input  wire [`BRIDGE_PACKET_WIDTH-1:0] fifo_rd_data,
    output wire                        fifo_rd_en,
    output wire                        sclk,
    output wire                        cs_n,
    output reg  [3:0]                  data_out
);
    localparam [2:0] STATE_IDLE = 3'd0;
    localparam [2:0] STATE_FETCH = 3'd1;
    localparam [2:0] STATE_SEND = 3'd2;
    localparam [2:0] STATE_GAP = 3'd3;
    localparam [2:0] LAST_OUTPUT_INDEX = 3'd6;

    reg [2:0] state, state_nxt;
    reg [2:0] output_index;
    reg [`BRIDGE_PACKET_WIDTH-1:0] packet;
    reg clk_en;

    assign fifo_rd_en = rst_n && (state == STATE_IDLE) && !fifo_empty;
    // CS is active only while the seven 4-bit transfers are being clocked out.
    assign sclk = clk && clk_en;
    assign cs_n = !clk_en;

    always @(*) begin
        state_nxt = state;
        case (state)
            STATE_IDLE: if (!fifo_empty) state_nxt = STATE_FETCH;
            STATE_FETCH: if (fifo_rd_valid) state_nxt = STATE_SEND;
            STATE_SEND: if (output_index == LAST_OUTPUT_INDEX)
                            state_nxt = STATE_GAP;
            STATE_GAP: state_nxt = STATE_IDLE;
            default: state_nxt = STATE_IDLE;
        endcase
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= STATE_IDLE;
            output_index <= 3'd0;
        end else begin
            state <= state_nxt;
            if ((state == STATE_FETCH) && fifo_rd_valid)
                output_index <= 3'd0;
            else if ((state == STATE_SEND) &&
                     (output_index != LAST_OUTPUT_INDEX))
                output_index <= output_index + 3'd1;
        end
    end
    always @(posedge clk) begin
        if (rst_n && (state == STATE_FETCH) && fifo_rd_valid)
            packet <= fifo_rd_data;
    end
    always @(negedge clk or negedge rst_n) begin
        if (!rst_n)
            clk_en <= 1'b0;
        else begin
            // Data is launched on the falling edge and sampled on the next
            // rising edge, matching QSPI mode 0.
            clk_en <= (state == STATE_SEND);
        end
    end
    always @(negedge clk) begin
        if (rst_n && (state == STATE_SEND)) begin
            case (output_index)
                3'd0: data_out <= packet[27:24];
                3'd1: data_out <= packet[23:20];
                3'd2: data_out <= packet[19:16];
                3'd3: data_out <= packet[15:12];
                3'd4: data_out <= packet[11:8];
                3'd5: data_out <= packet[7:4];
                default: data_out <= packet[3:0];
            endcase
        end
    end
endmodule
