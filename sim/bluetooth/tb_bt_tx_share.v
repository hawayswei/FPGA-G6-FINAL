// ============================================================================
// Testbench : tb_bt_tx_share
// DUT       : bt_msg_tx + bt_cfg_report sharing one UART line, wired exactly
//             as in guardian_top (tx ANDed, report waits for msg busy_o,
//             msg waits for report busy_o via hold_i). 16 clocks per bit.
// Checks    : 1. alert request and '?' query in the SAME clock cycle: the
//                report starts first (the alert is latched one clock later)
//                and the alert follows right after it, about 35 ms late
//             2. query first, alert arrives in the middle of the report
//             3. alert first, query arrives in the middle of the alert
//             In every case the phone receives two complete lines, never
//             mixed, with no framing error, and nothing is lost.
// Run time  : finishes by itself (about 0.5 ms of simulated time).
// Expected  : prints "TB PASS".
// ============================================================================
`timescale 1ns / 1ps

module tb_bt_tx_share;

    localparam CPB = 16;
    localparam [8*34-1:0] REPORT = {"CFG A H170 L0.60 U3.00 F009 W053", 8'h0D, 8'h0A};
    localparam [8*6-1:0]  ALERT  = {"FALL", 8'h0D, 8'h0A};

    reg        clk_i = 1'b0, rst_n_i = 1'b0;
    reg  [7:0] req   = 8'd0;
    reg        query = 1'b0;
    wire       msg_tx, msg_busy, rep_tx, rep_busy;
    wire       line = msg_tx & rep_tx;
    wire [7:0] rx_data;
    wire       rx_valid;

    always #4 clk_i = ~clk_i;

    bt_msg_tx #(.CLKS_PER_BIT(CPB)) u_msg (
        .clk_i (clk_i), .rst_n_i (rst_n_i), .req_i (req), .hold_i (rep_busy),
        .tx_o (msg_tx), .busy_o (msg_busy)
    );
    bt_cfg_report #(.CLKS_PER_BIT(CPB)) u_rep (
        .clk_i (clk_i), .rst_n_i (rst_n_i), .query_i (query), .line_busy_i (msg_busy),
        .mode_i (2'd0), .height_i (8'd170), .lft_cg_i (9'd60), .uft_cg_i (9'd300),
        .ff_min_i (8'd9), .window_i (8'd53), .tx_o (rep_tx), .busy_o (rep_busy)
    );
    bt_uart_rx #(.CLKS_PER_BIT(CPB)) u_phone (
        .clk_i (clk_i), .rst_n_i (rst_n_i), .rx_i (line),
        .data_o (rx_data), .valid_o (rx_valid)
    );

    // both transmitters driving low at the same time = collision
    integer errors = 0, collisions = 0, n_rx = 0;
    reg [8*64-1:0] got = 0;
    always @(posedge clk_i) begin
        if (!msg_tx && !rep_tx) collisions = collisions + 1;
        if (rx_valid) begin got = {got[8*63-1:0], rx_data}; n_rx = n_rx + 1; end
    end

    task pulse_req;   begin @(posedge clk_i); req <= 8'd1; @(posedge clk_i); req <= 8'd0; end endtask
    task pulse_query; begin @(posedge clk_i); query <= 1'b1; @(posedge clk_i); query <= 1'b0; end endtask

    // wait until both transmitters stayed idle for 2 character times
    // (there is a one-clock gap between the two lines, so one idle clock
    // is not enough)
    integer quiet;
    task wait_quiet;
        begin
            quiet = 0;
            while (quiet < 20 * CPB) begin
                @(posedge clk_i);
                quiet = (msg_busy || rep_busy) ? 0 : quiet + 1;
            end
        end
    endtask

    task expect_pair(input [8*24-1:0] what, input report_first);
        begin
            if (n_rx != 40) begin
                errors = errors + 1;
                $display("TB ERROR %0s: received %0d chars, expected 40", what, n_rx);
            end else if (report_first ? (got[8*40-1:0] !== {REPORT, ALERT})
                                      : (got[8*40-1:0] !== {ALERT, REPORT})) begin
                errors = errors + 1;
                $display("TB ERROR %0s: lines mixed or wrong order", what);
            end
            n_rx = 0; got = 0;
        end
    endtask

    initial begin
        repeat (4) @(posedge clk_i);
        rst_n_i = 1'b1;
        repeat (4) @(posedge clk_i);

        // 1. same cycle: the report starts, the alert waits for it
        @(posedge clk_i); req <= 8'd1; query <= 1'b1;
        @(posedge clk_i); req <= 8'd0; query <= 1'b0;
        wait_quiet;
        expect_pair("same cycle", 1'b1);

        // 2. report first, alert in the middle of it
        pulse_query;
        repeat (100 * CPB) @(posedge clk_i);
        pulse_req;
        wait_quiet;
        expect_pair("query first", 1'b1);

        // 3. alert first, query in the middle of it
        pulse_req;
        repeat (20 * CPB) @(posedge clk_i);
        pulse_query;
        wait_quiet;
        expect_pair("alert first", 1'b0);

        if (collisions) begin
            errors = errors + 1;
            $display("TB ERROR: both transmitters low together on %0d clocks", collisions);
        end
        if (errors == 0) $display("TB PASS");
        else             $display("TB FAIL: %0d errors", errors);
        $finish;
    end

endmodule
