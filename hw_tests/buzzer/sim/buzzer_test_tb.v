// -----------------------------------------------------------------------------
// Module : buzzer_test_tb
// Purpose: Self-checking testbench for buzzer_test_top with shortened
//          durations. Counts SIG rising edges and high cycles per test.
//          Prints "RESULT: PASS" or "RESULT: FAIL".
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module buzzer_test_tb;
`ifdef SIG_LOW
    parameter POL = 1;          // compile with xvlog -d SIG_LOW
`else
    parameter POL = 0;
`endif
    reg        clk = 1'b0;
    reg  [3:0] btn = 4'd0;
    reg  [1:0] sw  = 2'b01;     // sw0 left UP before programming
    wire [3:0] led;
    wire       pin;
    wire       sig = pin ^ POL;  // logical level, 1 = sound on
    integer    errors = 0;
    integer    checks = 0;

    always #4 clk = ~clk;       // 125 MHz

    buzzer_test_top #(
        .BEEP_CYC     (1000),
        .ALARM_ON_CYC (400),
        .ALARM_OFF_CYC(600),
        .ALARM_PULSES (3),
        .TONE_CYC     (2000),
        .PASSIVE_HALF (20),
        .TONE0_HALF   (50),
        .TONE1_HALF   (25),
        .TONE2_HALF   (10),
        .TONE3_HALF   (5),
        .SIG_ACTIVE_LOW(POL)
    ) dut (
        .sysclk_i(clk), .btn_i(btn), .sw_i(sw), .led_o(led),
        .buzzer_sig_o(pin)
    );

    // ---------------- monitors ----------------
    integer rise_cnt = 0;
    integer hi_cnt   = 0;
    integer pat_rise = 0;
    reg     sig_d    = 1'b0;
    reg     pat_d    = 1'b0;
    always @(posedge clk) begin
        if (sig === 1'b1)               hi_cnt   = hi_cnt + 1;
        if (sig === 1'b1 && !sig_d)     rise_cnt = rise_cnt + 1;
        if (led[1] === 1'b1 && !pat_d)  pat_rise = pat_rise + 1;
        if (led[0] !== sig) begin
            errors = errors + 1;
            $display("FAIL led0 != sig at %t", $realtime);
        end
        if (sig === 1'bx) begin
            errors = errors + 1;
            $display("FAIL sig is X at %t", $realtime);
        end
        sig_d = (sig === 1'b1);
        pat_d = (led[1] === 1'b1);
    end

    task clear;
        begin
            rise_cnt = 0;
            hi_cnt   = 0;
            pat_rise = 0;
        end
    endtask

    task press;
        input integer b;
        begin
            btn[b] = 1'b1;
            repeat (10) @(posedge clk);
            btn[b] = 1'b0;
        end
    endtask

    task expect_range;
        input [255:0] name;
        input integer val;
        input integer lo;
        input integer hi;
        begin
            checks = checks + 1;
            if (val < lo || val > hi) begin
                errors = errors + 1;
                $display("FAIL %0s = %0d, expected %0d..%0d", name, val, lo, hi);
            end else begin
                $display("ok   %0s = %0d", name, val);
            end
        end
    endtask

    initial begin
        repeat (20) @(posedge clk);

        // T1: switch left up at power-up -> must stay muted
        clear;
        press(1);
        repeat (1500) @(posedge clk);
        expect_range("T1 muted rises", rise_cnt, 0, 0);
        expect_range("T1 pattern rises", pat_rise, 1, 1);
        expect_range("T1 led3 enabled", led[3], 0, 0);

        // T2: toggle sw0 down then up -> enabled
        sw[0] = 1'b0;
        repeat (10) @(posedge clk);
        sw[0] = 1'b1;
        repeat (10) @(posedge clk);
        expect_range("T2 led3 enabled", led[3], 1, 1);

        // T3: short beep, active drive (steady high)
        clear;
        press(1);
        repeat (1500) @(posedge clk);
        expect_range("T3 beep rises", rise_cnt, 1, 1);
        expect_range("T3 beep high", hi_cnt, 1000, 1000);

        // T4: alarm pattern, 3 pulses of 400 on / 600 off
        clear;
        press(2);
        repeat (3500) @(posedge clk);
        expect_range("T4 alarm rises", rise_cnt, 3, 3);
        expect_range("T4 alarm high", hi_cnt, 1200, 1200);

        // T5: tone sweep 50/25/10/5 half periods, 2000 cycles each
        clear;
        press(3);
        repeat (2000) @(posedge clk);
        expect_range("T5 tone0 rises", rise_cnt, 19, 21);
        clear;
        repeat (2000) @(posedge clk);
        expect_range("T5 tone1 rises", rise_cnt, 39, 41);
        clear;
        repeat (2000) @(posedge clk);
        expect_range("T5 tone2 rises", rise_cnt, 99, 101);
        clear;
        repeat (2000) @(posedge clk);
        expect_range("T5 tone3 rises", rise_cnt, 199, 201);
        expect_range("T5 tone3 high", hi_cnt, 990, 1010);
        clear;
        repeat (500) @(posedge clk);
        expect_range("T5 silent after", hi_cnt, 0, 0);

        // T6: passive drive, beep = 2 kHz-style square (half 20)
        sw[1] = 1'b1;
        repeat (10) @(posedge clk);
        expect_range("T6 led2 passive", led[2], 1, 1);
        clear;
        press(1);
        repeat (1500) @(posedge clk);
        expect_range("T6 beep rises", rise_cnt, 24, 26);
        expect_range("T6 beep high", hi_cnt, 490, 510);
        sw[1] = 1'b0;

        // T7: mute in the middle of the alarm
        clear;
        press(2);
        repeat (200) @(posedge clk);
        sw[0] = 1'b0;
        repeat (5) @(posedge clk);
        clear;
        repeat (3000) @(posedge clk);
        expect_range("T7 muted high", hi_cnt, 0, 0);
        expect_range("T7 pattern still runs", pat_rise, 2, 2);
        sw[0] = 1'b1;

        // T8: btn0 reset stops the alarm
        repeat (10) @(posedge clk);
        press(2);
        repeat (100) @(posedge clk);
        press(0);
        repeat (5) @(posedge clk);
        clear;
        repeat (3000) @(posedge clk);
        expect_range("T8 after reset high", hi_cnt, 0, 0);
        expect_range("T8 led3 still enabled", led[3], 1, 1);

        if (errors == 0) $display("RESULT: PASS (%0d checks)", checks);
        else             $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #1000000;
        $display("RESULT: FAIL (timeout)");
        $finish;
    end
endmodule
