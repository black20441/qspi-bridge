// =============================================================================
// qspi_slave_test_driver : synthesizable QSPI stimulus and parameter checker.
// -----------------------------------------------------------------------------
// TEST_START is a switch input, synchronized and debounced in the clk domain.
// One stable high starts one batch. Return low after completion to rearm.
// TEST_DATA contains FRAME_COUNT 40-bit frames, leftmost frame first.
// SCLK_OUT = clk frequency / (2 * SCLK_HALF_CYCLES), mode 0, ten edges/frame.
// PARM_DATA/REQ connect to the slave path output; ACK uses two-phase handshaking.
// A timeout requires coordinated reset of this driver and the slave path.
// =============================================================================
module qspi_slave_test_driver #(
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
    input  wire        PARM_REQ,
    input  wire [36:0] PARM_DATA,
    output reg         SCLK_OUT,
    output reg         CS_N_OUT,
    output wire [3:0]  D_OUT,
    output reg         PARM_ACK,
    output wire        TEST_BUSY,
    output reg         TEST_DONE,
    output reg         TEST_PASS,
    output reg         TEST_FAIL,
    output reg         TEST_TIMEOUT,
    output reg  [31:0] CHECKED_COUNT,
    output reg  [36:0] EXPECTED_DATA,
    output reg  [36:0] RECEIVED_DATA
);
    localparam integer DATA_WIDTH = FRAME_COUNT * 40;
    localparam integer DIV_WIDTH = (SCLK_HALF_CYCLES > 1) ? $clog2(SCLK_HALF_CYCLES) : 1;
    localparam integer FILTER_WIDTH = (DEBOUNCE_CYCLES > 1) ? $clog2(DEBOUNCE_CYCLES) : 1;
    localparam integer TIMEOUT_WIDTH = (TIMEOUT_CYCLES > 1) ? $clog2(TIMEOUT_CYCLES) : 1;
    localparam [DIV_WIDTH-1:0] DIV_LAST = SCLK_HALF_CYCLES[DIV_WIDTH-1:0] - 1'b1;
    localparam [FILTER_WIDTH-1:0] FILTER_LAST = DEBOUNCE_CYCLES[FILTER_WIDTH-1:0] - 1'b1;
    localparam [TIMEOUT_WIDTH-1:0] TIMEOUT_LAST = TIMEOUT_CYCLES[TIMEOUT_WIDTH-1:0] - 1'b1;
    localparam [3:0] STATE_IDLE = 4'd0;
    localparam [3:0] STATE_PRIME = 4'd1;
    localparam [3:0] STATE_LOAD = 4'd2;
    localparam [3:0] STATE_SEND = 4'd3;
    localparam [3:0] STATE_WAIT = 4'd4;
    localparam [3:0] STATE_GAP = 4'd5;
    localparam [3:0] STATE_GUARD = 4'd6;
    localparam [3:0] STATE_FINISH = 4'd7;

    wire test_rst_n;
    (* async_reg = "true" *) reg start_meta, start_sync;
    (* async_reg = "true" *) reg req_meta, req_sync;
    reg req_settled;
    reg start_filtered;
    reg start_armed;
    reg [FILTER_WIDTH-1:0] filter_count;
    reg [DIV_WIDTH-1:0] divider_count;
    reg [TIMEOUT_WIDTH-1:0] timeout_count;
    reg [3:0] state, state_nxt;
    reg [2:0] prime_count;
    reg [3:0] sample_index;
    reg [3:0] gap_count;
    reg [31:0] frame_index;
    reg response_seen;

    // The large data register is synchronously loaded for each batch, then
    // shifted one whole frame at a time. Bulk data registers have no reset.
    reg [DATA_WIDTH-1:0] test_data;
    reg [39:0] frame_shift;
    wire start_batch;
    wire clock_active;
    wire half_tick;
    wire receive_parameter;
    wire parameter_error;
    wire timeout_hit;

    reset_sync u_reset (
        .clk(clk),
        .rst_n(rst_n),
        .rst_sync_n(test_rst_n)
    );

    assign TEST_BUSY = (state != STATE_IDLE);
    assign D_OUT = CS_N_OUT ? 4'h0 : frame_shift[39:36];
    assign start_batch = (state == STATE_IDLE) && start_filtered &&
                         start_armed && !TEST_TIMEOUT;
    assign clock_active = (state == STATE_PRIME) || (state == STATE_SEND);
    assign half_tick = (divider_count == DIV_LAST);
    // Additional stable phase cycle before sampling the bundled payload.
    assign receive_parameter = TEST_BUSY && (req_sync != PARM_ACK) &&
                               (req_sync == req_settled);
    assign parameter_error = receive_parameter &&
                             (((state != STATE_SEND) && (state != STATE_WAIT)) ||
                              response_seen || (PARM_DATA != EXPECTED_DATA));
    assign timeout_hit = (state == STATE_WAIT) && !response_seen &&
                         !receive_parameter && (timeout_count == TIMEOUT_LAST);

    always @(posedge clk or negedge test_rst_n) begin
        if (!test_rst_n) begin
            start_meta <= 1'b0;
            start_sync <= 1'b0;
            req_meta <= 1'b0;
            req_sync <= 1'b0;
            req_settled <= 1'b0;
        end else begin
            start_meta <= TEST_START;
            start_sync <= start_meta;
            req_meta <= PARM_REQ;
            req_sync <= req_meta;
            req_settled <= req_sync;
        end
    end

    always @(posedge clk or negedge test_rst_n) begin
        if (!test_rst_n) begin
            filter_count <= {FILTER_WIDTH{1'b0}};
            start_filtered <= 1'b0;
            start_armed <= 1'b1;
        end else begin
            if (start_sync == start_filtered)
                filter_count <= {FILTER_WIDTH{1'b0}};
            else if (filter_count == FILTER_LAST) begin
                start_filtered <= start_sync;
                filter_count <= {FILTER_WIDTH{1'b0}};
            end else
                filter_count <= filter_count + 1'b1;
            if (start_batch)
                start_armed <= 1'b0;
            else if ((state == STATE_IDLE) && !start_filtered)
                start_armed <= 1'b1;
        end
    end

    always @(*) begin
        state_nxt = state;
        case (state)
            STATE_IDLE: if (start_batch) state_nxt = STATE_PRIME;
            STATE_PRIME: if (half_tick && SCLK_OUT && (prime_count == 3'd3))
                             state_nxt = STATE_LOAD;
            STATE_LOAD: state_nxt = STATE_SEND;
            STATE_SEND: if (half_tick && SCLK_OUT && (sample_index == 4'd9))
                            state_nxt = STATE_WAIT;
            STATE_WAIT: begin
                if (response_seen)
                    state_nxt = (frame_index == FRAME_COUNT[31:0] - 32'd1) ? STATE_GUARD : STATE_GAP;
                else if (timeout_hit)
                    state_nxt = STATE_FINISH;
            end
            STATE_GAP: if (gap_count == 4'd7) state_nxt = STATE_LOAD;
            STATE_GUARD: if (gap_count == 4'd15) state_nxt = STATE_FINISH;
            STATE_FINISH: state_nxt = STATE_IDLE;
            default: state_nxt = STATE_IDLE;
        endcase
    end

    always @(posedge clk or negedge test_rst_n) begin
        if (!test_rst_n) begin
            state <= STATE_IDLE;
            divider_count <= {DIV_WIDTH{1'b0}};
            timeout_count <= {TIMEOUT_WIDTH{1'b0}};
            prime_count <= 3'd0;
            sample_index <= 4'd0;
            frame_index <= 32'd0;
            gap_count <= 4'd0;
            SCLK_OUT <= 1'b0;
            CS_N_OUT <= 1'b1;
        end else begin
            state <= state_nxt;
            if (!clock_active || half_tick)
                divider_count <= {DIV_WIDTH{1'b0}};
            else
                divider_count <= divider_count + 1'b1;
            if (state != STATE_WAIT || response_seen || receive_parameter)
                timeout_count <= {TIMEOUT_WIDTH{1'b0}};
            else if (!timeout_hit)
                timeout_count <= timeout_count + 1'b1;
            if ((state == STATE_GAP) || (state == STATE_GUARD))
                gap_count <= gap_count + 1'b1;
            else
                gap_count <= 4'd0;
            if (start_batch)
                prime_count <= 3'd0;
            else if ((state == STATE_PRIME) && half_tick && SCLK_OUT)
                prime_count <= prime_count + 1'b1;
            if (start_batch)
                frame_index <= 32'd0;
            else if ((state == STATE_GAP) && (gap_count == 4'd7))
                frame_index <= frame_index + 1'b1;
            if (state == STATE_LOAD)
                CS_N_OUT <= 1'b0;
            else if ((state == STATE_SEND) && half_tick && SCLK_OUT &&
                     (sample_index == 4'd9))
                CS_N_OUT <= 1'b1;
            if (state == STATE_LOAD)
                sample_index <= 4'd0;
            else if ((state == STATE_SEND) && half_tick && SCLK_OUT &&
                     (sample_index != 4'd9))
                sample_index <= sample_index + 1'b1;
            if (clock_active && half_tick)
                SCLK_OUT <= !SCLK_OUT;
        end
    end

    always @(posedge clk or negedge test_rst_n) begin
        if (!test_rst_n) begin
            PARM_ACK <= 1'b0;
            response_seen <= 1'b0;
            CHECKED_COUNT <= 32'd0;
            TEST_DONE <= 1'b0;
            TEST_PASS <= 1'b0;
            TEST_FAIL <= 1'b0;
            TEST_TIMEOUT <= 1'b0;
        end else begin
            if (receive_parameter)
                PARM_ACK <= req_sync;
            if (receive_parameter)
                response_seen <= 1'b1;
            else if (state == STATE_LOAD)
                response_seen <= 1'b0;
            if (start_batch)
                CHECKED_COUNT <= 32'd0;
            else if (receive_parameter)
                CHECKED_COUNT <= CHECKED_COUNT + 1'b1;
            if (start_batch)
                TEST_FAIL <= 1'b0;
            else if (parameter_error || timeout_hit)
                TEST_FAIL <= 1'b1;
            if (timeout_hit)
                TEST_TIMEOUT <= 1'b1;
            if (start_batch) begin
                TEST_DONE <= 1'b0;
                TEST_PASS <= 1'b0;
            end else if (state == STATE_FINISH) begin
                TEST_DONE <= 1'b1;
                TEST_PASS <= !TEST_FAIL && !receive_parameter &&
                             (CHECKED_COUNT == FRAME_COUNT[31:0]);
            end
        end
    end

    always @(posedge clk) begin
        if (test_rst_n) begin
            if (start_batch)
                test_data <= TEST_DATA;
            else if (state == STATE_LOAD)
                test_data <= test_data << 40;
            if (state == STATE_LOAD) begin
                frame_shift <= test_data[DATA_WIDTH-1 -: 40];
                EXPECTED_DATA <= test_data[DATA_WIDTH-1 -: 37];
            end else if ((state == STATE_SEND) && half_tick && SCLK_OUT &&
                         (sample_index != 4'd9))
                frame_shift <= {frame_shift[35:0], 4'h0};
            if (receive_parameter)
                RECEIVED_DATA <= PARM_DATA;
        end
    end
endmodule
