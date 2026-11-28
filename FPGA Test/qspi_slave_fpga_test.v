// =============================================================================
// qspi_slave_fpga_test : on-FPGA loopback test of the complete slave data path.
// -----------------------------------------------------------------------------
// Connect clk to a 30-MHz clock, rst_n to coordinated reset and TEST_START to
// a switch. TEST_DONE/PASS/FAIL remain visible until the next test or reset.
// QSPI and parameter signals remain internal, marked for ILA observation.
// Board pin assignments and generated-clock constraints are board-specific.
// =============================================================================
`include "bridge_defs.vh"
module qspi_slave_fpga_test #(
    parameter RX_FIFO_DEPTH = `BRIDGE_RX_FIFO_DEPTH,
    parameter integer FRAME_COUNT = 8,
    parameter integer SCLK_HALF_CYCLES = 4,
    parameter integer DEBOUNCE_CYCLES = 300000,
    parameter integer TIMEOUT_CYCLES = 30000,
    parameter [FRAME_COUNT*40-1:0] TEST_DATA = {
        40'h091A2B3C48, 40'h091A2B3C4F,
        40'hFFFFFFFFFF, 40'h0000000000,
        40'h8000000000, 40'h13579BDEA8,
        40'h2468ACE058, 40'hA5C39E71D8
    }
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        TEST_START,
    output wire        TEST_BUSY,
    output wire        TEST_DONE,
    output wire        TEST_PASS,
    output wire        TEST_FAIL,
    output wire        TEST_TIMEOUT
);
    wire sys_rst_n;
    // Internal debug taps consume no board pins. Vivado recognizes mark_debug;
    // other FPGA tools can select these nets using their own debug flow.
    (* mark_debug = "true" *) wire [31:0] CHECKED_COUNT;
    (* mark_debug = "true" *) wire [36:0] EXPECTED_DATA;
    (* mark_debug = "true" *) wire [36:0] RECEIVED_DATA;
    (* mark_debug = "true" *) wire SCLK_TEST;
    (* mark_debug = "true" *) wire CS_N_TEST;
    (* mark_debug = "true" *) wire [3:0] D_TEST;
    (* mark_debug = "true" *) wire [36:0] PARM_OUT;
    (* mark_debug = "true" *) wire PARM_OUT_REQ;
    (* mark_debug = "true" *) wire PARM_OUT_ACK;

    reset_sync u_sys_reset (
        .clk(clk),
        .rst_n(rst_n),
        .rst_sync_n(sys_rst_n)
    );

    qspi_slave_test_driver #(
        .FRAME_COUNT(FRAME_COUNT),
        .SCLK_HALF_CYCLES(SCLK_HALF_CYCLES),
        .DEBOUNCE_CYCLES(DEBOUNCE_CYCLES),
        .TIMEOUT_CYCLES(TIMEOUT_CYCLES),
        .TEST_DATA(TEST_DATA)
    ) u_test_driver (
        .clk(clk),
        .rst_n(rst_n),
        .TEST_START(TEST_START),
        .PARM_REQ(PARM_OUT_REQ),
        .PARM_DATA(PARM_OUT),
        .SCLK_OUT(SCLK_TEST),
        .CS_N_OUT(CS_N_TEST),
        .D_OUT(D_TEST),
        .PARM_ACK(PARM_OUT_ACK),
        .TEST_BUSY(TEST_BUSY),
        .TEST_DONE(TEST_DONE),
        .TEST_PASS(TEST_PASS),
        .TEST_FAIL(TEST_FAIL),
        .TEST_TIMEOUT(TEST_TIMEOUT),
        .CHECKED_COUNT(CHECKED_COUNT),
        .EXPECTED_DATA(EXPECTED_DATA),
        .RECEIVED_DATA(RECEIVED_DATA)
    );

    qspi_slave_path #(
        .RX_FIFO_DEPTH(RX_FIFO_DEPTH)
    ) u_slave_path (
        .clk(clk),
        .sys_rst_n(sys_rst_n),
        .rst_n(rst_n),
        .SCLK_IN(SCLK_TEST),
        .CS_N_IN(CS_N_TEST),
        .D_IN(D_TEST),
        .PARM_OUT(PARM_OUT),
        .PARM_OUT_REQ(PARM_OUT_REQ),
        .PARM_OUT_ACK(PARM_OUT_ACK)
    );
endmodule
