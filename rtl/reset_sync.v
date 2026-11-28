// =============================================================================
// reset_sync : asynchronous assertion, two-clock synchronous release.
// Contract: rst_n must assert in both FIFO domains; a stopped clock holds reset.
// Reference: docs/architecture_specification.md, section 8.3.
// =============================================================================
module reset_sync (
    input  wire clk,
    input  wire rst_n,
    output wire rst_sync_n
);
    (* async_reg = "true" *) reg [1:0] release_sync;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            release_sync <= 2'b00;
        else
            release_sync <= {release_sync[0], 1'b1};
    end

    assign rst_sync_n = release_sync[1];
endmodule
