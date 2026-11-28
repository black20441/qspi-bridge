// =============================================================================
// qspi_slave_path : QSPI slave and CPU-to-ASIC parameter path.
// -----------------------------------------------------------------------------
// This is the left path in figure 3 of Interface(1).pdf. The bridge receives
// ten 4-bit QSPI samples as a slave, stores five marked bytes in an asynchronous
// FIFO, assembles word40[39:3], and sends the 37-bit parameter to the ASIC.
// Reference: docs/Interface(1).pdf, figure 3; architecture_specification.md,
// sections 4 and 5.
// =============================================================================
`include "bridge_defs.vh"
module qspi_slave_path #(
    parameter RX_FIFO_DEPTH = `BRIDGE_RX_FIFO_DEPTH
) (
    input  wire                       clk,
    input  wire                       sys_rst_n,
    input  wire                       rst_n,
    input  wire                       SCLK_IN,
    input  wire                       CS_N_IN,
    input  wire [3:0]                 D_IN,
    output wire [`BRIDGE_PARAM_WIDTH-1:0] PARM_OUT,
    output wire                       PARM_OUT_REQ,
    input  wire                       PARM_OUT_ACK
);
    wire rx_rst_n;
    wire rx_wr_en;
    wire rx_full;
    wire rx_rd_en;
    wire rx_empty;
    wire rx_rd_valid;
    wire [`BRIDGE_RX_ENTRY_WIDTH-1:0] rx_wr_data;
    wire [`BRIDGE_RX_ENTRY_WIDTH-1:0] rx_rd_data;
    wire param_valid;
    wire param_ready;
    wire [`BRIDGE_PARAM_WIDTH-1:0] param_data;

    reset_sync u_rx_reset (
        .clk(SCLK_IN),
        .rst_n(rst_n),
        .rst_sync_n(rx_rst_n)
    );
    qspi_rx u_qspi_rx (
        .sclk(SCLK_IN),
        .rst_n(rx_rst_n),
        .cs_n(CS_N_IN),
        .fifo_full(rx_full),
        .data_in(D_IN),
        .fifo_wr_en(rx_wr_en),
        .fifo_wr_data(rx_wr_data)
    );
    async_fifo #(
        .DATA_WIDTH(`BRIDGE_RX_ENTRY_WIDTH),
        .DEPTH(RX_FIFO_DEPTH)
    ) u_rx_fifo (
        .wr_clk(SCLK_IN),
        .wr_rst_n(rx_rst_n),
        .rd_clk(clk),
        .rd_rst_n(sys_rst_n),
        .wr_en(rx_wr_en),
        .rd_en(rx_rd_en),
        .wr_data(rx_wr_data),
        .wr_full(rx_full),
        .rd_empty(rx_empty),
        .rd_valid(rx_rd_valid),
        .rd_data(rx_rd_data)
    );
    rx_assembler u_assembler (
        .clk(clk),
        .rst_n(sys_rst_n),
        .fifo_empty(rx_empty),
        .fifo_rd_valid(rx_rd_valid),
        .out_ready(param_ready),
        .fifo_rd_data(rx_rd_data),
        .fifo_rd_en(rx_rd_en),
        .out_valid(param_valid),
        .out_data(param_data)
    );
    asic_tx u_asic_tx (
        .clk(clk),
        .rst_n(sys_rst_n),
        .in_valid(param_valid),
        .parm_ack(PARM_OUT_ACK),
        .in_data(param_data),
        .in_ready(param_ready),
        .parm_req(PARM_OUT_REQ),
        .parm_data(PARM_OUT)
    );
endmodule
