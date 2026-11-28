`timescale 1ns/1ps
// Full-bridge directed and seeded random tests in one simulation top.
// Pin-level drivers/scoreboards. Hierarchical references below are monitors,
// reset alignment and coverage only; no force/deposit of DUT state is used.
module tb_qspi_bridge;
    parameter RX_FIFO_DEPTH = 64;
    parameter TX_FIFO_DEPTH = 16;
    localparam realtime CLK_PERIOD = 33.334;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg SCLK_IN = 1'b0, CS_N_IN = 1'b1;
    reg [3:0] D_IN = 4'h0;
    reg [7:0] PARM_IN = 8'h00;
    reg PARM_IN_REQ = 1'b0, PARM_OUT_ACK = 1'b0;
    wire SCLK_OUT, CS_N_OUT, PARM_IN_ACK, PARM_OUT_REQ;
    wire [3:0] D_OUT;
    wire [36:0] PARM_OUT;
    bit ack_enable = 1'b1, allow_drops = 1'b0, waves = 1'b0;
    realtime ack_delay = CLK_PERIOD;
    bit [36:0] expected_params[$];
    bit [27:0] expected_packets[$];
    reg [19:0] reference_timestamp = 20'h00000;
    integer param_count = 0, packet_count = 0, dropped_count = 0;
    integer rx_full_cycles = 0, tx_stall_cycles = 0, wrap_count = 0;
    integer req_rises = 0, req_falls = 0;
    integer reset_count = 0;
    integer tx_service_cycles = 0, tx_service_max = 0;
    integer random_iters = 200;
    integer random_short = 0, random_long = 0, random_fast = 0, random_slow = 0;
    integer random_delayed_acks = 0, random_overlap = 0;
    bit random_active = 1'b0;
    bit tx_active = 1'b0;
    reg [36:0] held_param;
    reg held_req;
    bit param_busy = 1'b0;
    realtime param_last_change = 0.0;
    realtime param_ack_change = -100.0;
    string wave_file;
`ifdef FSDB_DUMP
    string fsdb_file;
`endif

    qspi_bridge #(
        .RX_FIFO_DEPTH(RX_FIFO_DEPTH),
        .TX_FIFO_DEPTH(TX_FIFO_DEPTH)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .SCLK_IN(SCLK_IN),
        .CS_N_IN(CS_N_IN),
        .D_IN(D_IN),
        .PARM_IN(PARM_IN),
        .PARM_IN_REQ(PARM_IN_REQ),
        .PARM_IN_ACK(PARM_IN_ACK),
        .PARM_OUT(PARM_OUT),
        .PARM_OUT_REQ(PARM_OUT_REQ),
        .PARM_OUT_ACK(PARM_OUT_ACK),
        .SCLK_OUT(SCLK_OUT),
        .CS_N_OUT(CS_N_OUT),
        .D_OUT(D_OUT)
    );
    always #(CLK_PERIOD/2.0) clk = ~clk;

    task automatic rx_idle(input integer cycles, input realtime half_period);
        CS_N_IN = 1'b1;
        repeat (cycles) begin
            #(half_period); SCLK_IN = 1'b1;
            #(half_period); SCLK_IN = 1'b0;
        end
    endtask

    task automatic rx_frame(input bit [39:0] word40, input integer sample_count,
                            input realtime half_period, input bit expect_delivery);
        bit [39:0] shift_word;
        shift_word = word40;
        if (expect_delivery) expected_params.push_back(word40[39:3]);
        CS_N_IN = 1'b0;
        for (int i = 0; i < sample_count; i++) begin
            D_IN = shift_word[39:36];
            #(half_period); SCLK_IN = 1'b1;
            #(half_period); SCLK_IN = 1'b0;
            shift_word = {shift_word[35:0], 4'hD};
        end
        #5; CS_N_IN = 1'b1;
        #20;
    endtask

    // With no older wrap marker, the two synchronizer edges, detection edge and
    // settle edge put the specified snapshot on the fourth clk after REQ.
    task automatic send_event(input bit [7:0] value, input bit random_phase = 1'b0);
        if (random_phase) #($urandom_range(80, 1) + 0.125);
        else @(negedge clk);
        PARM_IN = value;
        #10;
        PARM_IN_REQ = ~PARM_IN_REQ;
        repeat (4) @(posedge clk);
        expected_packets.push_back({reference_timestamp, value});
        wait (PARM_IN_ACK == PARM_IN_REQ);
        #10;
    endtask

    task automatic reset_bridge;
        rst_n = 1'b0;
        CS_N_IN = 1'b1;
        SCLK_IN = 1'b0;
        PARM_IN_REQ = 1'b0;
        ack_enable = 1'b1;
        allow_drops = 1'b0;
        reset_count++;
        #100000;
        rst_n = 1'b1;
        rx_idle(4, 20.0);
        #100000;
    endtask

    task automatic drain_and_check;
        #30000;
        if (expected_params.size() != 0 || expected_packets.size() != 0)
            $fatal(1, "Unconsumed traffic: params=%0d packets=%0d", expected_params.size(), expected_packets.size());
        if (param_busy || tx_active || (PARM_OUT_REQ !== PARM_OUT_ACK) ||
            (PARM_IN_REQ !== PARM_IN_ACK))
            $fatal(1, "Traffic queues empty but a transaction is still active");
    endtask

    // Drive exactly ten sampling edges, then leave SCLK stopped while the
    // system-clock side must deliver the whole parameter. Holding SCLK high
    // is an extra edge-dependency stress case; the normal idle level is low.
    task automatic check_rx_stop(input bit [39:0] word40,
                                 input realtime half_period,
                                 input bit hold_sclk_high);
        bit [39:0] shift_word;
        bit [$clog2(RX_FIFO_DEPTH):0] final_write_pointer;
        bit [$clog2(RX_FIFO_DEPTH):0] committed_write_pointer;
        integer final_write_address;
        integer delivered_before;
        shift_word = word40;
        delivered_before = param_count;
        expected_params.push_back(word40[39:3]);
        CS_N_IN = 1'b0;
        for (int i = 0; i < 10; i++) begin
            D_IN = shift_word[39:36];
            #(half_period);
            if (i == 9) begin
                if (dut.u_qspi_slave_path.rx_full) $fatal(1, "Stopped-clock test requires FIFO space");
                final_write_pointer = dut.u_qspi_slave_path.u_rx_fifo.wr_bin;
                final_write_address = final_write_pointer % RX_FIFO_DEPTH;
                committed_write_pointer = final_write_pointer + 1'b1;
            end
            SCLK_IN = 1'b1;
            if (i == 9) begin
                // Observe after NBA updates, before any falling/extra edge.
                #0.001;
                if (dut.u_qspi_slave_path.u_rx_fifo.wr_bin !== committed_write_pointer ||
                    dut.u_qspi_slave_path.u_rx_fifo.mem[final_write_address] !== {2'b01, word40[7:0]})
                    $fatal(1, "Last byte/EOF not committed on SCLK rising edge ten");
                #(half_period - 0.001);
            end else
                #(half_period);
            if (i != 9 || !hold_sclk_high) SCLK_IN = 1'b0;
            shift_word = {shift_word[35:0], 4'hD};
        end
        #5; CS_N_IN = 1'b1;
        #5; D_IN = ~word40[3:0];
        // No rx_idle or new frame is allowed to supply a delayed FIFO write.
        #2000;
        if (SCLK_IN !== hold_sclk_high ||
            dut.u_qspi_slave_path.u_rx_fifo.wr_bin !== committed_write_pointer ||
            dut.u_qspi_slave_path.u_rx_fifo.mem[final_write_address] !== {2'b01, word40[7:0]})
            $fatal(1, "Stopped SCLK or CS deassertion changed the committed tail");
        if (param_count != delivered_before + 1 || expected_params.size() != 0 ||
            PARM_OUT !== word40[39:3] || param_busy || (PARM_OUT_REQ !== PARM_OUT_ACK))
            $fatal(1, "Parameter was not delivered exactly once while SCLK stopped");
        $display("RX_STOP_PASS rising_edges=10 stopped_level=%0b half_period_ns=%0.3f last_byte=%h parameter=%h",
            hold_sclk_high, half_period, word40[7:0], PARM_OUT);
        // Return the stress case to mode-0 idle only after delivery is checked.
        SCLK_IN = 1'b0;
        #20;
    endtask

    task automatic rx_stop_suite;
        realtime slow_half_period;
        slow_half_period = (RX_FIFO_DEPTH < 8) ? 50.125 : 8.375;
        $display("CASE last byte committed on edge ten, then SCLK stops");
        check_rx_stop(40'h13579BDEA8, slow_half_period, 1'b0);
        check_rx_stop(40'h2468ACE058, 20.000, 1'b0);
        check_rx_stop(40'hFEDCBA9870, 50.125, 1'b0);
        check_rx_stop(40'hA5C39E71D8, 20.000, 1'b1);
        $display("RX_STOP_SUITE_PASS cases=4");
    endtask

    task automatic random_traffic;
        integer initial_params, initial_packets;
        initial_params = param_count;
        initial_packets = packet_count;
        random_active = 1'b1;
        fork
            begin : random_cpu
                bit [39:0] word40;
                integer frame_kind, sample_count, completed;
                realtime half_period;
                for (int n = 0; n < random_iters; n++) begin
                    // Keep this phase lossless, even with small FIFO depths and
                    // delayed ACK. Overflow is exercised by the directed phase.
                    wait (!param_busy && (PARM_OUT_REQ == PARM_OUT_ACK));
                    half_period = $urandom_range(53, 8) + 0.375;
                    // Constrain the first two cases to cover both clock ratios
                    // and malformed-frame classes with every random seed.
                    if (n == 0) half_period = $urandom_range(15, 8) + 0.375;
                    if (n == 1) half_period = $urandom_range(53, 20) + 0.375;
                    if (half_period < CLK_PERIOD/2.0) random_fast++;
                    else random_slow++;
                    rx_idle(4, half_period);
                    #($urandom_range(300, 1) + 0.125);
                    frame_kind = $urandom_range(4, 0);
                    if (n == 0) frame_kind = 0;
                    if (n == 1) frame_kind = 1;
                    case (frame_kind)
                        0: begin sample_count = $urandom_range(9, 1); random_short++; end
                        1: begin sample_count = $urandom_range(16, 11); random_long++; end
                        default: sample_count = 10;
                    endcase
                    word40 = {8'($urandom), $urandom};
                    completed = param_count;
                    rx_frame(word40, sample_count, half_period, sample_count >= 10);
                    if (sample_count < 10) begin
                        // A fresh valid frame must not contain the old fragment.
                        #($urandom_range(300, 1) + 0.125);
                        word40 = {8'($urandom), $urandom};
                        rx_frame(word40, 10, half_period, 1'b1);
                    end
                    wait (param_count == completed + 1);
                    wait (!param_busy && (PARM_OUT_REQ == PARM_OUT_ACK));
                end
            end
            begin : random_asic
                bit [7:0] value;
                for (int n = 0; n < random_iters*3; n++) begin
                    value = 8'($urandom);
                    send_event(value, 1'b1);
                    #($urandom_range(120, 0));
                end
            end
        join
        drain_and_check();
        random_active = 1'b0;
        if (param_count - initial_params != random_iters ||
            packet_count - initial_packets != random_iters*3)
            $fatal(1, "Random traffic missing/duplicated: params=%0d packets=%0d",
                param_count - initial_params, packet_count - initial_packets);
        if (random_iters >= 32 && (random_short == 0 || random_long == 0 ||
            random_fast == 0 || random_slow == 0 || random_delayed_acks == 0 || random_overlap == 0))
            $fatal(1, "Random traffic did not cover all scenario classes");
    endtask

    task automatic random_reset_recovery;
        bit [39:0] word40;
        integer partial_samples, tx_cut_edges;
        realtime half_period;
        for (int n = 0; n < 3; n++) begin
            ack_enable = 1'b0;
            word40 = {8'($urandom), $urandom};
            rx_frame(word40, 10, 30.0, 1'b1);
            wait (param_busy);
            // Reset cuts an RX fragment, an unacknowledged parameter and an
            // active TX frame together. Peers discard the interrupted traffic.
            partial_samples = $urandom_range(9, 1);
            half_period = $urandom_range(53, 8) + 0.375;
            CS_N_IN = 1'b0;
            repeat (partial_samples) begin
                D_IN = 4'($urandom);
                #(half_period); SCLK_IN = 1'b1;
                #(half_period); SCLK_IN = 1'b0;
            end
            send_event(8'($urandom), 1'b1);
            wait (!CS_N_OUT);
            tx_cut_edges = $urandom_range(6, 1);
            repeat (tx_cut_edges) @(posedge SCLK_OUT);
            #($urandom_range(15, 1));
            $display("RANDOM_RESET rx_samples_4bit=%0d tx_edges=%0d", partial_samples, tx_cut_edges);
            reset_bridge();
            word40 = {8'($urandom), $urandom};
            rx_frame(word40, 10, half_period, 1'b1);
            send_event(8'($urandom), 1'b1);
            drain_and_check();
        end
    endtask

    // An independent free-running reference checks the timestamp even while all
    // external traffic is stopped, including the complete 2^20-cycle rollover.
    always @(posedge clk or negedge dut.sys_rst_n) begin
        if (!dut.sys_rst_n)
            reference_timestamp <= 20'h00000;
        else
            reference_timestamp <= reference_timestamp + 20'd1;
    end
    always @(posedge clk) begin : counter_monitor
        bit wrapping;
        wrapping = dut.sys_rst_n && (reference_timestamp == 20'hFFFFF);
        if (dut.sys_rst_n && dut.u_qspi_master_path.tx_full && dut.u_qspi_master_path.event_valid) tx_stall_cycles++;
        #1;
        if (dut.sys_rst_n && dut.u_qspi_master_path.timestamp !== reference_timestamp)
            $fatal(1, "Timestamp stopped or advanced incorrectly");
        if (wrapping) begin
            expected_packets.push_back(28'hFFFFFAA);
            wrap_count++;
        end
    end
    always @(posedge SCLK_IN)
        if (dut.u_qspi_slave_path.rx_rst_n && dut.u_qspi_slave_path.rx_full) rx_full_cycles++;

    // Count service intervals only while the TX FIFO remains nonempty.
    // A packet already being sent must not starve the next queued packet.
    always @(posedge clk) begin
        if (!dut.sys_rst_n || dut.u_qspi_master_path.tx_empty)
            tx_service_cycles = 0;
        else if (dut.u_qspi_master_path.tx_rd_en) begin
            if (tx_service_cycles > tx_service_max) tx_service_max = tx_service_cycles;
            if (tx_service_cycles > 12) $fatal(1, "TX service interval exceeds 12 clocks");
            tx_service_cycles = 1;
        end else begin
            tx_service_cycles++;
            if (tx_service_cycles > 12) $fatal(1, "Queued TX packet starved");
        end
    end

    always @(negedge rst_n) begin
        expected_params.delete();
        expected_packets.delete();
        PARM_OUT_ACK = 1'b0;
        param_busy = 1'b0;
    end
    always @(PARM_OUT_ACK) if (rst_n) param_ack_change = $realtime;
    always @(PARM_OUT) begin
        if (rst_n && $realtime - param_ack_change < 10.0)
            $fatal(1, "ASIC output hold after ACK is shorter than 10 ns");
        param_last_change = $realtime;
    end
    initial begin : asic_parameter_sink
        bit [36:0] wanted;
        bit matched;
        integer delay_ns;
        forever begin
            wait (rst_n && (PARM_OUT_REQ != PARM_OUT_ACK));
            held_param = PARM_OUT;
            held_req = PARM_OUT_REQ;
            param_busy = 1'b1;
            if ($realtime - param_last_change < CLK_PERIOD - 0.002)
                $fatal(1, "ASIC payload not stable for one clock before REQ");
            if (held_req) req_rises++; else req_falls++;
            matched = 1'b0;
            while (expected_params.size() != 0 && !matched) begin
                wanted = expected_params.pop_front();
                if (PARM_OUT === wanted) matched = 1'b1;
                else if (allow_drops) dropped_count++;
                else $fatal(1, "ASIC data got=%h expected=%h", PARM_OUT, wanted);
            end
            if (!matched) $fatal(1, "Unexpected/corrupt ASIC parameter %h", PARM_OUT);
            param_count++;
            wait (!rst_n || ack_enable);
            if (random_active) begin
                delay_ns = $urandom_range(2500, 34);
                if (random_delayed_acks == 0) delay_ns = $urandom_range(2500, 1001);
                if (delay_ns > 1000) random_delayed_acks++;
                #(delay_ns + 0.125);
            end else #(ack_delay);
            if (rst_n) PARM_OUT_ACK = held_req;
            param_busy = 1'b0;
        end
    end
    always @(negedge clk) begin
        if (rst_n && param_busy && (PARM_OUT_ACK != held_req)) begin
            if (PARM_OUT !== held_param || PARM_OUT_REQ !== held_req)
                $fatal(1, "ASIC output changed before acknowledgement");
        end
        if (rst_n && (PARM_IN_REQ == PARM_IN_ACK) && dut.u_qspi_master_path.event_valid)
            $fatal(1, "ASIC input acknowledged before FIFO commit");
    end

    integer tx_edges = 0;
    bit [27:0] tx_shift;
    realtime tx_last_rise = 0.0, tx_cs_start = 0.0, tx_last_end = 0.0;
    always @(negedge CS_N_OUT) begin
        if (rst_n) begin
            if (tx_active) $fatal(1, "Overlapping output frames");
            if (tx_last_end != 0 && $realtime - tx_last_end < CLK_PERIOD - 0.002)
                $fatal(1, "Output CS high interval too short");
            tx_active = 1'b1;
            tx_edges = 0;
            tx_shift = 28'h0000000;
            tx_cs_start = $realtime;
        end
    end
    always @(posedge SCLK_OUT) begin
        if (rst_n) begin
            if (!tx_active || CS_N_OUT) $fatal(1, "Clock outside output frame");
            if (tx_edges == 0 && $realtime - tx_cs_start < CLK_PERIOD/2.0 - 0.002)
                $fatal(1, "Output CS setup too short");
            if (tx_edges > 0 && (($realtime - tx_last_rise < CLK_PERIOD - 0.002) ||
                                ($realtime - tx_last_rise > CLK_PERIOD + 0.002)))
                $fatal(1, "Output SCLK is not the forwarded 30-MHz clock");
            if ($isunknown(D_OUT)) $fatal(1, "Unknown QSPI output data");
            tx_last_rise = $realtime;
            tx_shift = {tx_shift[23:0], D_OUT};
            tx_edges++;
            if (random_active && !CS_N_IN) random_overlap++;
        end
    end
    always @(posedge CS_N_OUT) begin : tx_scoreboard
        bit [27:0] wanted;
        if (rst_n && tx_active) begin
            if (tx_edges != 7) $fatal(1, "Output frame has %0d clocks, expected 7", tx_edges);
            if ($realtime - tx_last_rise < CLK_PERIOD/2.0 - 0.002)
            $fatal(1, "Last 4-bit sample hold too short");
            if (expected_packets.size() == 0) $fatal(1, "Unexpected packet %h", tx_shift);
            wanted = expected_packets.pop_front();
            if (tx_shift !== wanted) $fatal(1, "QSPI got=%h expected=%h at %t", tx_shift, wanted, $time);
            packet_count++;
            tx_last_end = $realtime;
        end
        tx_active = 1'b0;
    end
    always @(negedge rst_n) begin
        tx_active = 1'b0;
        tx_last_end = 0.0;
    end

    initial begin : stimulus
        integer before_params, before_packets, before_wraps, before_stalls;
        bit [39:0] random_word;
        if (RX_FIFO_DEPTH < 4 || (RX_FIFO_DEPTH & (RX_FIFO_DEPTH-1)) != 0 ||
            TX_FIFO_DEPTH < 4 || (TX_FIFO_DEPTH & (TX_FIFO_DEPTH-1)) != 0)
            $fatal(1, "FIFO depths must be powers of two >= 4");
        if ($value$plusargs("RAND_ITERS=%d", random_iters)) begin end
        if (random_iters < 1 || random_iters > 1000)
            $fatal(1, "RAND_ITERS must be in 1..1000");
        waves = ($test$plusargs("WAVES") != 0);
        if (waves) begin
            if (!$value$plusargs("WAVE_FILE=%s", wave_file)) wave_file = "bridge.vcd";
            $dumpfile(wave_file);
            $dumpvars(0, tb_qspi_bridge);
        end
        if ($test$plusargs("FSDB")) begin
`ifdef FSDB_DUMP
            if (!$value$plusargs("FSDB_FILE=%s", fsdb_file)) fsdb_file = "bridge.fsdb";
            $fsdbDumpfile(fsdb_file);
            // Keep FSDB continuous through natural rollover waits. Include
            // all RTL hierarchy and FIFO memories for interactive Verdi debug.
            $fsdbDumpvars(0, tb_qspi_bridge, "+all");
`else
            $fatal(1, "FSDB requires +define+FSDB_DUMP and the Verdi PLI at compile time");
`endif
        end
        // The initial high/low/high 100-us intervals follow the source diagram.
        #1; rst_n = 1'b1;
        #100000;
        reset_bridge();
        if ($test$plusargs("RX_STOP_ONLY")) begin
            rx_stop_suite();
            $finish;
        end
        $display("CASE packing, bit truncation, malformed frames");
        rx_frame(40'h091A2B3C48, 10, 20.0, 1);
        rx_frame(40'h091A2B3C4F, 10, 20.0, 1);
        rx_frame(40'hFFFFFFFFFF, 10, 30.0, 1);
        rx_frame(40'h0000000000, 10, 20.0, 1);
        for (int n = 1; n < 10; n++) begin
            rx_frame(40'hFEDCBA9876, n, 10.0, 0);
            rx_frame(40'hABCDEF0100 + n*8, 10, 30.0, 1);
        end
        rx_frame(40'hCAFEBABE18, 14, 30.0, 1);
        drain_and_check();

        $display("CASE concurrent independent traffic and output FIFO backpressure");
        before_stalls = tx_stall_cycles;
        fork
            begin
                for (int n = 0; n < 24; n++) begin
                    random_word = {8'($urandom), $urandom};
                    rx_frame(random_word, 10, (n % 2) ? 10.0 : 50.0, 1);
                    #500;
                end
            end
            begin
                for (int n = 0; n < TX_FIFO_DEPTH*5 + 40; n++)
                    send_event(n[7:0] ^ 8'h53);
            end
        join
        drain_and_check();
        if (tx_stall_cycles == before_stalls) $fatal(1, "Output FIFO full was not exercised");

        $display("CASE input FIFO overflow, partial frames and recovery");
        ack_enable = 1'b0;
        allow_drops = 1'b1;
        before_params = param_count;
        for (int n = 0; n < RX_FIFO_DEPTH + 16; n++) begin
            random_word = {8'($urandom), $urandom};
            rx_frame(random_word, 10, 8.0, 1);
        end
        // Input backpressure must not stop ASIC events or the output master.
        send_event(8'hE1);
        #1000;
        if (rx_full_cycles == 0) $fatal(1, "Input FIFO full was not exercised");
        ack_enable = 1'b1;
        #100000;
        dropped_count += expected_params.size();
        expected_params.delete();
        allow_drops = 1'b0;
        if (dropped_count == 0 || param_count <= before_params) $fatal(1, "Missing overflow coverage");
        rx_idle(4, 20.0);
        rx_frame(40'hDEADBEEF18, 10, 30.0, 1);
        drain_and_check();

        $display("CASE reset during stalled ASIC transaction and RX half-byte");
        ack_enable = 1'b0;
        rx_frame(40'hACED123458, 10, 30.0, 1);
        wait (param_busy);
        CS_N_IN = 1'b0;
        D_IN = 4'hA;
        #20; SCLK_IN = 1'b1;
        #20; SCLK_IN = 1'b0;
        reset_bridge();
        rx_frame(40'h0001234568, 10, 20.0, 1);
        send_event(8'h39);
        drain_and_check();

        $display("CASE reset during active output QSPI frame");
        send_event(8'h7C);
        wait (!CS_N_OUT);
        repeat (2) @(posedge SCLK_OUT);
        #2;
        reset_bridge();
        rx_frame(40'h8000000000, 10, 20.0, 1);
        send_event(8'h91);
        drain_and_check();

        $display("CASE seeded random bidirectional traffic, RAND_ITERS=%0d", random_iters);
        random_traffic();
        $display("CASE reset at random RX/TX frame positions and recovery");
        random_reset_recovery();
        $display("RANDOM_PASS iterations=%0d params=%0d events=%0d short=%0d long=%0d fast=%0d slow=%0d delayed_acks=%0d overlap_edges=%0d resets=3",
            random_iters, random_iters, random_iters*3, random_short, random_long,
            random_fast, random_slow, random_delayed_acks, random_overlap);

        if (!$test$plusargs("QUICK")) begin
            $display("CASE natural 20-bit wrap, coincident AA event, duplicate wire code");
            before_packets = packet_count;
            before_wraps = wrap_count;
            if (waves) $dumpoff;
            wait (reference_timestamp == 20'hFFFFC);
            if (waves) $dumpon;
            send_event(8'hAA);
            drain_and_check();
            if (wrap_count != before_wraps + 1 || packet_count != before_packets + 2)
                $fatal(1, "Coincident event/wrap was lost or deduplicated");
            $display("CASE natural wrap with no events and stopped RX SCLK");
            before_packets = packet_count;
            before_wraps = wrap_count;
            if (waves) $dumpoff;
            wait (reference_timestamp == 20'hFFFFC);
            if (waves) $dumpon;
            wait (wrap_count == before_wraps + 1);
            drain_and_check();
            if (packet_count != before_packets + 1) $fatal(1, "Idle wrap marker missing");
        end
        rx_stop_suite();
        if (req_rises == 0 || req_falls == 0) $fatal(1, "Both ASIC request phases must be exercised");
        $display("BRIDGE_PASS RX=%0d TX=%0d params=%0d packets=%0d drops=%0d rx_full=%0d tx_stall=%0d wraps=%0d resets=%0d tx_service_max=%0d",
            RX_FIFO_DEPTH, TX_FIFO_DEPTH, param_count, packet_count, dropped_count,
            rx_full_cycles, tx_stall_cycles, wrap_count, reset_count, tx_service_max);
        $finish;
    end
    initial begin
        #150000000;
        $fatal(1, "Global watchdog timeout");
    end
endmodule
