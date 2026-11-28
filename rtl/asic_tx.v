// =============================================================================
// asic_tx : send one stable 37-bit payload per REQ phase change.
// Contract: both phases reset to zero; ASIC keeps ACK until the next request.
// Payload settles for one clk before REQ toggles and is held through synced ACK.
// Reference: docs/architecture_specification.md, sections 5.3 and 8.2.
// =============================================================================
`include "bridge_defs.vh"
module asic_tx (
    input  wire                       clk,
    input  wire                       rst_n,
    input  wire                       in_valid,
    input  wire                       parm_ack,
    input  wire [`BRIDGE_PARAM_WIDTH-1:0] in_data,
    output wire                       in_ready,
    output reg                        parm_req,
    output reg  [`BRIDGE_PARAM_WIDTH-1:0] parm_data
);
    localparam [1:0] STATE_IDLE = 2'd0;
    localparam [1:0] STATE_SETUP = 2'd1;
    localparam [1:0] STATE_WAIT_ACK = 2'd2;
    reg [1:0] state, state_nxt;
    (* async_reg = "true" *) reg ack_meta, ack_sync;

    // A new payload is accepted only after the synchronized ACK catches up
    // with the request phase from the previous transaction.
    assign in_ready = rst_n && (state == STATE_IDLE) &&
                      (ack_sync == parm_req);
    always @(*) begin
        state_nxt = state;
        case (state)
            STATE_IDLE: if (in_valid && in_ready) state_nxt = STATE_SETUP;
            STATE_SETUP: state_nxt = STATE_WAIT_ACK;
            STATE_WAIT_ACK: if (ack_sync == parm_req) state_nxt = STATE_IDLE;
            default: state_nxt = STATE_IDLE;
        endcase
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ack_meta <= 1'b0;
            ack_sync <= 1'b0;
        end else begin
            ack_meta <= parm_ack;
            ack_sync <= ack_meta;
        end
    end
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= STATE_IDLE;
            parm_req <= 1'b0;
        end else begin
            state <= state_nxt;
            // Toggle REQ only after the payload has been stable for one setup
            // cycle.
            if (state == STATE_SETUP)
                parm_req <= !parm_req;
        end
    end
    always @(posedge clk) begin
        if (in_valid && in_ready)
            parm_data <= in_data;
    end
endmodule
