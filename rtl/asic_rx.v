// =============================================================================
// asic_rx : bundled-data receive with two-phase acknowledgement.
// Contract: ASIC holds data and REQ until ACK. capture_enable blocks new samples
// behind an outstanding wrap marker. ACK changes only after output commit.
// Two REQ synchronizers and one settle cycle precede timestamp/data sampling.
// Reference: docs/architecture_specification.md, sections 6.1 and 8.2.
// =============================================================================
`include "bridge_defs.vh"
module asic_rx (
    input  wire                           clk,
    input  wire                           rst_n,
    input  wire                           parm_req,
    input  wire                           capture_enable,
    input  wire                           out_ready,
    input  wire [`BRIDGE_EVENT_WIDTH-1:0]     parm_data,
    input  wire [`BRIDGE_TIMESTAMP_WIDTH-1:0] timestamp,
    output reg                            parm_ack,
    output wire                           out_valid,
    output reg  [`BRIDGE_PACKET_WIDTH-1:0]    out_data
);
    localparam [1:0] STATE_IDLE = 2'd0;
    localparam [1:0] STATE_SETTLE = 2'd1;
    localparam [1:0] STATE_PENDING = 2'd2;
    reg [1:0] state, state_nxt;
    reg request_phase;
    (* async_reg = "true" *) reg req_meta, req_sync;
    wire capture;

    // The settle state gives the synchronized REQ one full clk before the
    // bundled data and timestamp are sampled.
    assign out_valid = rst_n && (state == STATE_PENDING);
    assign capture = rst_n && (state == STATE_SETTLE) && capture_enable;
    always @(*) begin
        state_nxt = state;
        case (state)
            STATE_IDLE: if (req_sync != parm_ack) state_nxt = STATE_SETTLE;
            STATE_SETTLE: if (capture_enable) state_nxt = STATE_PENDING;
            STATE_PENDING: if (out_ready) state_nxt = STATE_IDLE;
            default: state_nxt = STATE_IDLE;
        endcase
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            req_meta <= 1'b0;
            req_sync <= 1'b0;
        end else begin
            req_meta <= parm_req;
            req_sync <= req_meta;
        end
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= STATE_IDLE;
            request_phase <= 1'b0;
            parm_ack <= 1'b0;
        end else begin
            state <= state_nxt;
            if (capture)
                request_phase <= req_sync;
            if (out_valid && out_ready)
                parm_ack <= request_phase;
        end
    end
    always @(posedge clk) begin
        if (capture)
            out_data <= {timestamp, parm_data};
    end
endmodule
