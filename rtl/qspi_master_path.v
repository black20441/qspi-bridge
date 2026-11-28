// =============================================================================
// qspi_master_path : ASIC-to-CPU event path and QSPI master.
// -----------------------------------------------------------------------------
// This is the right path in figure 3 of Interface(1).pdf. ASIC events enter
// through REQ/ACK, are combined with the free-running 20-bit timestamp, ordered
// with wrap markers, buffered in the synchronous output FIFO, and serialized by
// the bridge-generated QSPI clock.
// Reference: docs/Interface(1).pdf, figure 3; architecture_specification.md,
// sections 4, 6 and 7.
// =============================================================================
`include "bridge_defs.vh"
module qspi_master_path #(
    parameter TX_FIFO_DEPTH = `BRIDGE_TX_FIFO_DEPTH
) (
    input  wire                       clk,
    input  wire                       sys_rst_n,
    input  wire [`BRIDGE_EVENT_WIDTH-1:0] PARM_IN,
    input  wire                       PARM_IN_REQ,
    output wire                       PARM_IN_ACK,
    output wire                       SCLK_OUT,
    output wire                       CS_N_OUT,
    output wire [3:0]                 D_OUT
);
    wire [`BRIDGE_TIMESTAMP_WIDTH-1:0] timestamp;
    wire wrap_tick;
    wire capture_enable;
    wire event_valid;
    wire event_ready;
    wire [`BRIDGE_PACKET_WIDTH-1:0] event_data;
    wire tx_wr_en;
    wire tx_full;
    wire tx_rd_en;
    wire tx_empty;
    wire tx_rd_valid;
    wire [`BRIDGE_PACKET_WIDTH-1:0] tx_wr_data;
    wire [`BRIDGE_PACKET_WIDTH-1:0] tx_rd_data;

    timestamp u_timestamp (
        .clk(clk),
        .rst_n(sys_rst_n),
        .timestamp(timestamp),
        .wrap_tick(wrap_tick)
    );
    asic_rx u_asic_rx (
        .clk(clk),
        .rst_n(sys_rst_n),
        .parm_req(PARM_IN_REQ),
        .capture_enable(capture_enable),
        .out_ready(event_ready),
        .parm_data(PARM_IN),
        .timestamp(timestamp),
        .parm_ack(PARM_IN_ACK),
        .out_valid(event_valid),
        .out_data(event_data)
    );
    event_arbiter u_event_arbiter (
        .clk(clk),
        .rst_n(sys_rst_n),
        .wrap_tick(wrap_tick),
        .event_valid(event_valid),
        .fifo_full(tx_full),
        .event_data(event_data),
        .capture_enable(capture_enable),
        .event_ready(event_ready),
        .fifo_wr_en(tx_wr_en),
        .fifo_wr_data(tx_wr_data)
    );
    sync_fifo #(
        .DATA_WIDTH(`BRIDGE_PACKET_WIDTH),
        .DEPTH(TX_FIFO_DEPTH)
    ) u_tx_fifo (
        .clk(clk),
        .rst_n(sys_rst_n),
        .wr_en(tx_wr_en),
        .rd_en(tx_rd_en),
        .wr_data(tx_wr_data),
        .wr_full(tx_full),
        .rd_empty(tx_empty),
        .rd_valid(tx_rd_valid),
        .rd_data(tx_rd_data)
    );
    qspi_tx u_qspi_tx (
        .clk(clk),
        .rst_n(sys_rst_n),
        .fifo_empty(tx_empty),
        .fifo_rd_valid(tx_rd_valid),
        .fifo_rd_data(tx_rd_data),
        .fifo_rd_en(tx_rd_en),
        .sclk(SCLK_OUT),
        .cs_n(CS_N_OUT),
        .data_out(D_OUT)
    );
endmodule
