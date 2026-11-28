// =============================================================================
// timestamp : independent 20-bit 30-MHz modulo counter.
// Contract: wrap_tick describes the edge with pre-increment count == FFFFF.
// No traffic or FIFO condition can pause or clear the counter.
// Reference: docs/architecture_specification.md, section 6.2.
// =============================================================================
`include "bridge_defs.vh"
module timestamp (
    input  wire                           clk,
    input  wire                           rst_n,
    output reg  [`BRIDGE_TIMESTAMP_WIDTH-1:0] timestamp,
    output wire                           wrap_tick
);
    assign wrap_tick = rst_n && (&timestamp);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            timestamp <= {`BRIDGE_TIMESTAMP_WIDTH{1'b0}};
        else
            timestamp <= timestamp + {{(`BRIDGE_TIMESTAMP_WIDTH-1){1'b0}}, 1'b1};
    end
endmodule
