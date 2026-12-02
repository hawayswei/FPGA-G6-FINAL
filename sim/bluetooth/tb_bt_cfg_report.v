// ============================================================================
// Testbench : tb_bt_cfg_report
// DUT       : bt_cfg_report (CLKS_PER_BIT shortened to 16 so it runs fast)
// Checks    : 1. a query sends exactly "CFG E H170 L0.70 U2.50 F007 W053\r\n"
//             2. a query while line_busy_i = 1 waits, then is answered
//             3. settings that change during a report do not show up in it
//             4. a second query during a report is answered after it
//             5. busy_o covers the whole report, tx stays idle otherwise
// Run time  : about 0.2 ms of simulated time ("run 300us"; never "run all"
//             in the Vivado MCP/Tcl console).
// Expected  : prints "TB PASS".
// ============================================================================
`timescale 1ns / 1ps

module tb_bt_cfg_report;

    localparam CPB = 16;                 // clocks per UART bit in this test
    localparam LEN = 34;

    reg        clk_i   = 1'b0;
    reg        rst_n_i = 1'b0;
    reg        query_i = 1'b0;
    reg        line_busy_i = 1'b0;
    reg  [1:0] mode_i   = 2'd1;          // 0 adult, 1 elderly, 2 sport
    reg  [7:0] height_i = 8'd170;
    reg  [8:0] lft_cg_i = 9'd70;
    reg  [8:0] uft_cg_i = 9'd250;
    reg  [7:0] ff_min_i = 8'd7;
    reg  [7:0] window_i = 8'd53;
    wire       tx_o, busy_o;

    bt_cfg_report #(.CLKS_PER_BIT(CPB)) dut (
        .clk_i       (clk_i),
        .rst_n_i     (rst_n_i),
        .query_i     (query_i),
        .line_busy_i (line_busy_i),
        .mode_i      (mode_i),
        .height_i    (height_i),
        .lft_cg_i    (lft_cg_i),
        .uft_cg_i    (uft_cg_i),
        .ff_min_i    (ff_min_i),
        .window_i    (window_i),
        .tx_o        (tx_o),
        .busy_o      (busy_o)
    );

    always #4 clk_i = ~clk_i;

    integer errors = 0;

    // ---- UART receiver model: collects characters into rx_buf --------------
    reg [7:0] rx_buf [0:255];
    integer   rx_n = 0;
    integer   framing_errors = 0;
    reg [7:0] b;
    integer   k;
    always begin
        @(negedge tx_o);
        repeat (CPB / 2) @(posedge clk_i);             // middle of start bit
        if (tx_o !== 1'b0) framing_errors = framing_errors + 1;
        for (k = 0; k < 8; k = k + 1) begin
            repeat (CPB) @(posedge clk_i);
            b[k] = tx_o;
        end
        repeat (CPB) @(posedge clk_i);                 // stop bit
        if (tx_o !== 1'b1) framing_errors = framing_errors + 1;
        rx_buf[rx_n] = b;
        rx_n = rx_n + 1;
    end

    // tx must be idle (high) whenever the reporter is not busy
    always @(posedge clk_i)
        if (rst_n_i && !busy_o && tx_o !== 1'b1) begin
            errors = errors + 1;
            $display("ERROR: tx low while busy_o = 0 at %0t", $time);
        end

    task pulse_query;
        begin
            @(posedge clk_i); query_i <= 1'b1;
            @(posedge clk_i); query_i <= 1'b0;
        end
    endtask

    // busy_o drops for one cycle between two back-to-back reports (that gap
    // lets a waiting alert go first), so wait until it has stayed low a while
    task wait_idle;
        integer quiet;
        begin
            quiet = 0;
            while (quiet < 4) begin
                @(posedge clk_i);
                quiet = busy_o ? 0 : quiet + 1;
            end
            repeat (2 * CPB) @(posedge clk_i);         // let the receiver finish
        end
    endtask

    // compare LEN received characters starting at "from" with "text" + CR LF
    task expect_line(input integer from, input [8*32-1:0] text);
        integer i;
        reg [7:0] e;
        begin
            for (i = 0; i < LEN; i = i + 1) begin
                if (i < 32)       e = text[8*(31 - i) +: 8];
                else if (i == 32) e = 8'h0D;
                else              e = 8'h0A;
                if (rx_buf[from + i] !== e) begin
                    errors = errors + 1;
                    $display("ERROR: char %0d is '%c' (%h), expected '%c' (%h)",
                             from + i, rx_buf[from + i], rx_buf[from + i], e, e);
                end
            end
        end
    endtask

    integer t0;
    initial begin
        repeat (4) @(posedge clk_i);
        rst_n_i = 1'b1;
        repeat (4) @(posedge clk_i);

        // 1. plain query
        pulse_query;
        wait_idle;
        if (rx_n != LEN) begin errors = errors + 1; $display("ERROR: case 1 got %0d chars", rx_n); end
        expect_line(0, "CFG E H170 L0.70 U2.50 F007 W053");

        // 2. query while the other transmitter is busy
        mode_i = 2'd0; height_i = 8'd158; lft_cg_i = 9'd60; uft_cg_i = 9'd275;
        ff_min_i = 8'd8; window_i = 8'd48;
        line_busy_i = 1'b1;
        pulse_query;
        repeat (20 * CPB) @(posedge clk_i);
        if (busy_o || rx_n != LEN) begin
            errors = errors + 1; $display("ERROR: case 2 started while line busy");
        end
        line_busy_i = 1'b0;
        wait_idle;
        if (rx_n != 2 * LEN) begin errors = errors + 1; $display("ERROR: case 2 got %0d chars", rx_n - LEN); end
        expect_line(LEN, "CFG A H158 L0.60 U2.75 F008 W048");

        // 3 + 4. settings change during a report, and a second query arrives
        mode_i = 2'd2; height_i = 8'd185; lft_cg_i = 9'd50; uft_cg_i = 9'd380;
        ff_min_i = 8'd12; window_i = 8'd56;
        pulse_query;
        repeat (40 * CPB) @(posedge clk_i);             // in the middle of the line
        mode_i = 2'd1; height_i = 8'd145; lft_cg_i = 9'd70; uft_cg_i = 9'd220;
        ff_min_i = 8'd5; window_i = 8'd45;
        pulse_query;                                     // remembered
        wait_idle;
        if (rx_n != 4 * LEN) begin errors = errors + 1; $display("ERROR: case 3/4 got %0d chars", rx_n - 2 * LEN); end
        expect_line(2 * LEN, "CFG S H185 L0.50 U3.80 F012 W056");
        expect_line(3 * LEN, "CFG E H145 L0.70 U2.20 F005 W045");

        // 5. nothing more is sent without a query
        t0 = rx_n;
        repeat (200 * CPB) @(posedge clk_i);
        if (rx_n != t0) begin errors = errors + 1; $display("ERROR: unexpected characters"); end

        errors = errors + framing_errors;
        if (framing_errors) $display("ERROR: %0d framing errors", framing_errors);
        $display("tb_bt_cfg_report: %0d characters received, %0d errors", rx_n, errors);
        if (errors == 0) $display("TB PASS");
        else             $display("TB FAIL");
        $finish;
    end

endmodule
