// =============================================================================
// event_arbiter : order sampled events before their following wrap marker.
// Contract: event producer must obey capture_enable; full stalls all commits.
// At wrap edge a just-captured event is visible next cycle and takes priority.
// Reference: docs/architecture_specification.md, section 6.3.
// =============================================================================
`include "bridge_defs.vh"
module event_arbiter (
    input  wire                        clk,
    input  wire                        rst_n,
    input  wire                        wrap_tick,
    input  wire                        event_valid,
    input  wire                        fifo_full,
    input  wire [`BRIDGE_PACKET_WIDTH-1:0] event_data,
    output wire                        capture_enable,
    output wire                        event_ready,
    output wire                        fifo_wr_en,
    output wire [`BRIDGE_PACKET_WIDTH-1:0] fifo_wr_data
);
    reg wrap_pending;
    wire send_wrap;

    assign capture_enable = rst_n && !wrap_pending;
    assign event_ready = rst_n && !fifo_full;
    assign fifo_wr_en = rst_n && !fifo_full && (event_valid || wrap_pending);
    assign fifo_wr_data = event_valid ? event_data : `BRIDGE_WRAP_PACKET;
    assign send_wrap = fifo_wr_en && !event_valid;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            wrap_pending <= 1'b0;
        else if (wrap_tick)
            wrap_pending <= 1'b1;
        else if (send_wrap)
            wrap_pending <= 1'b0;
    end
endmodule
