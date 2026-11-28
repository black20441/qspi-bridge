// =============================================================================
// qspi_bridge : top-level Bridge defined by figure 3 of Interface(1).pdf.
// -----------------------------------------------------------------------------
// qspi_slave_path implements the QSPI-slave/Input-FIFO/ASIC-output direction.
// qspi_master_path implements the ASIC-input/timestamp/Output-FIFO/QSPI-master
// direction. This module owns the common 30 MHz reset release and only connects
// the two independent paths to the external interface.
// Reference: docs/Interface(1).pdf, figure 3 and interface table.
// =============================================================================
`include "bridge_defs.vh"
module qspi_bridge #(
    parameter RX_FIFO_DEPTH = `BRIDGE_RX_FIFO_DEPTH,
    parameter TX_FIFO_DEPTH = `BRIDGE_TX_FIFO_DEPTH
) (
    // Common clock and reset
    input  wire                       clk,
    input  wire                       rst_n,

    // RISC-V CPU -> Bridge: QSPI input, Bridge acts as slave
    input  wire                       SCLK_IN,
    input  wire                       CS_N_IN,
    input  wire [3:0]                 D_IN,

    // Bridge -> RISC-V CPU: QSPI output, Bridge acts as master
    output wire                       SCLK_OUT,
    output wire                       CS_N_OUT,
    output wire [3:0]                 D_OUT,

    // Asynchronous ASIC event interface
    input  wire [`BRIDGE_EVENT_WIDTH-1:0] PARM_IN,
    input  wire                       PARM_IN_REQ,
    output wire                       PARM_IN_ACK,

    // Asynchronous ASIC parameter interface; PARM_OUT is 37 bits in this RTL
    output wire [`BRIDGE_PARAM_WIDTH-1:0] PARM_OUT,
    output wire                       PARM_OUT_REQ,
    input  wire                       PARM_OUT_ACK
);
    wire sys_rst_n;

    reset_sync u_sys_reset (
        .clk(clk),
        .rst_n(rst_n),
        .rst_sync_n(sys_rst_n)
    );
    qspi_slave_path #(
        .RX_FIFO_DEPTH(RX_FIFO_DEPTH)
    ) u_qspi_slave_path (
        .clk(clk),
        .sys_rst_n(sys_rst_n),
        .rst_n(rst_n),
        .SCLK_IN(SCLK_IN),
        .CS_N_IN(CS_N_IN),
        .D_IN(D_IN),
        .PARM_OUT(PARM_OUT),
        .PARM_OUT_REQ(PARM_OUT_REQ),
        .PARM_OUT_ACK(PARM_OUT_ACK)
    );
    qspi_master_path #(
        .TX_FIFO_DEPTH(TX_FIFO_DEPTH)
    ) u_qspi_master_path (
        .clk(clk),
        .sys_rst_n(sys_rst_n),
        .PARM_IN(PARM_IN),
        .PARM_IN_REQ(PARM_IN_REQ),
        .PARM_IN_ACK(PARM_IN_ACK),
        .SCLK_OUT(SCLK_OUT),
        .CS_N_OUT(CS_N_OUT),
        .D_OUT(D_OUT)
    );
endmodule
