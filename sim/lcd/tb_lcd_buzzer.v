// -----------------------------------------------------------------------------
// Module : tb_lcd_buzzer
// Owner  : integrator (simulation only)
// Purpose: Self-checking testbench for lcd_status_screen, lcd_peak_meter and
//          buz_alarm.
//          The LCD model follows the HD44780 interface: 8-bit mode after
//          power-up, a function set with DL = 0 switches to 4-bit mode
//          (high nibble first), DL = 1 back to 8-bit mode; it keeps the
//          32 visible characters.
//          Checks: normal / no-sensor / mute / ASK / ALARM FALL / ALARM SOS
//          screens, recovery after an extra E pulse (4-bit desync), integer
//          square root of the peak and threshold, latch on the fall pulse,
//          buzzer patterns and mute.
//          Prints "TB PASS" or "TB FAIL (n errors)".
// Clock  : 125 MHz generated here
// Reset  : rst_n driven here
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_lcd_buzzer;
    reg clk = 1'b0;
    always #4 clk = ~clk;
    reg rst_n = 1'b0;

    // ---------------- DUT inputs ----------------
    reg signed [15:0] ax = 16'sd131, ay = -16'sd8, az = -16'sd240;
    reg        ok    = 1'b1;
    reg [1:0]  st    = 2'd0;
    reg [7:0]  left  = 8'd9;
    reg        sos   = 1'b0;
    reg [1:0]  mode  = 2'd0;
    reg [7:0]  h     = 8'd170;
    reg        mute  = 1'b0;
    reg        rsync = 1'b0;
    reg signed [8:0] tx2 = 9'sd67;     // 33.5 C
    reg        tok   = 1'b1;
    reg [2:0]  tz    = 3'd2;
    reg        sshow = 1'b0;

    // peak meter inputs
    reg        mv    = 1'b0;
    reg [23:0] msq   = 24'd0;
    reg [2:0]  fst   = 3'd0;
    reg [23:0] usq   = 24'd589824;    // 3.00 g = 768^2
    reg        fpls  = 1'b0;
    wire [11:0] peak, thr;

    wire       rs, e;
    wire [3:0] d;
    wire       sig, snd;

    lcd_peak_meter u_pk (
        .clk_i(clk), .rst_n_i(rst_n), .mag_valid_i(mv), .mag_sq_i(msq),
        .state_i(fst), .uft_sq_i(usq), .fall_i(fpls), .peak_o(peak), .thr_o(thr)
    );

    lcd_status_screen #(.LCD_PWR(100), .LCD_INIT(40), .LCD_WAIT(20), .LCD_PHASE(2), .XYZ_DIV(1)) u_scr (
        .clk_i(clk), .rst_n_i(rst_n),
        .accel_x_i(ax), .accel_y_i(ay), .accel_z_i(az), .accel_ok_i(ok),
        .sys_state_i(st), .ask_left_i(left), .alarm_sos_i(sos),
        .peak_i(peak), .thr_i(thr), .mode_i(mode), .height_i(h), .mute_i(mute), .resync_i(rsync),
        .temp_x2_i(tx2), .temp_ok_i(tok), .temp_zone_i(tz), .set_show_i(sshow),
        .lcd_rs_o(rs), .lcd_e_o(e), .lcd_d_o(d)
    );

    buz_alarm #(.ASK_PERIOD_CYC(1000), .ASK_ON_CYC(100), .ALARM_ON_CYC(200), .ALARM_OFF_CYC(200)) u_buz (
        .clk_i(clk), .rst_n_i(rst_n), .sys_state_i(st), .mute_i(mute),
        .sig_o(sig), .sound_o(snd)
    );

    // ---------------- HD44780 model ----------------
    reg        mode8   = 1'b1;
    reg        have_hi = 1'b0;
    reg [3:0]  hi_nib  = 4'd0;
    reg [6:0]  addr    = 7'd0;
    reg [7:0]  ram [0:127];
    integer    k;
    initial for (k = 0; k < 128; k = k + 1) ram[k] = 8'h20;

    task lcd_byte;
        input       r;
        input [7:0] b;
        begin
            if (r) begin
                ram[addr] = b;
                addr = addr + 7'd1;
            end else if (b == 8'h01) begin
                for (k = 0; k < 128; k = k + 1) ram[k] = 8'h20;
                addr = 7'd0;
            end else if (b[7]) begin
                addr = b[6:0];
            end else if (b[7:5] == 3'b001) begin
                mode8 = b[4];
                have_hi = 1'b0;
            end
        end
    endtask

    always @(negedge e) begin
        if (mode8) begin
            lcd_byte(rs, {d, 4'h0});          // D3..D0 not wired: read as 0
        end else if (!have_hi) begin
            hi_nib  = d;
            have_hi = 1'b1;
        end else begin
            have_hi = 1'b0;
            lcd_byte(rs, {hi_nib, d});
        end
    end

    function [127:0] row;
        input r;
        integer c;
        begin
            for (c = 0; c < 16; c = c + 1)
                row[8 * (15 - c) +: 8] = ram[(r ? 7'h40 : 7'h00) + c];
        end
    endfunction

    // ---------------- helpers ----------------
    integer errors = 0;
    integer inits = 0;                  // sync sequences sent (idx 0)
    always @(posedge clk) if (u_scr.lstart && u_scr.lidx == 6'd0) inits = inits + 1;

    // wait for two complete screen refreshes (start of line 1 address cmd)
    task frames;
        input integer n;
        integer f;
        begin
            for (f = 0; f < n; f = f + 1) begin
                @(posedge clk);
                wait (u_scr.lidx == 6'd8 && u_scr.lstate == 2'd1);
                @(posedge clk);
                wait (u_scr.lidx == 6'd41 && u_scr.ldrv_done);
            end
        end
    endtask

    task expect_screen;
        input [127:0] l0;
        input [127:0] l1;
        begin
            if (row(0) !== l0 || row(1) !== l1) begin
                errors = errors + 1;
                $display("FAIL: screen\n  got  [%s]\n       [%s]\n  want [%s]\n       [%s]", row(0), row(1), l0, l1);
            end else
                $display("ok  : [%s] [%s]", row(0), row(1));
        end
    endtask

    task check12;
        input [8*8-1:0] name;
        input [11:0]    got;
        input [11:0]    exp;
        begin
            if (got !== exp) begin
                errors = errors + 1;
                $display("FAIL: %0s = %0d, expected %0d", name, got, exp);
            end else
                $display("ok  : %0s = %0d", name, got);
        end
    endtask

    task sample;
        input [23:0] m;
        input [2:0]  s;
        begin
            @(posedge clk); msq <= m; fst <= s; mv <= 1'b1;
            @(posedge clk); mv <= 1'b0;
        end
    endtask

    // count buzzer high clocks over a window
    integer hi_cnt;
    task count_sig;
        input integer n;
        integer i;
        begin
            hi_cnt = 0;
            for (i = 0; i < n; i = i + 1) begin
                @(posedge clk);
                if (sig) hi_cnt = hi_cnt + 1;
            end
        end
    endtask

    initial begin
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        // ---- normal screen --------------------------------------------------
        frames(2);
        expect_screen("X+0.51 Y-0.03   ", "Z-0.93 A   33.5C");
        mode = 2'd1; h = 8'd158; mute = 1'b1;
        frames(2);
        expect_screen("X+0.51 Y-0.03 MU", "Z-0.93 E   33.5C");
        tx2 = 9'sd77; tz = 3'd4;           // 38.5 C, high zone
        frames(2);
        expect_screen("X+0.51 Y-0.03 MU", "Z-0.93 E HI38.5C");
        tx2 = 9'sd58; tz = 3'd0;           // 29.0 C, low zone
        frames(2);
        expect_screen("X+0.51 Y-0.03 MU", "Z-0.93 E LO29.0C");
        tok = 1'b0;
        frames(2);
        expect_screen("X+0.51 Y-0.03 MU", "Z-0.93 E NO TMP3");
        tok = 1'b1; tx2 = 9'sd67; tz = 3'd2;
        sshow = 1'b1;
        frames(2);
        expect_screen("SET E 158cm     ", "Z-0.93 E   33.5C");
        sshow = 1'b0;
        ok = 1'b0; mute = 1'b0; ax = 16'sd3000; ay = 16'sd0;
        frames(2);
        expect_screen("NO GY521        ", "Z-0.93 E   33.5C");
        ok = 1'b1; mode = 2'd0; h = 8'd170; ax = 16'sd131; ay = -16'sd8;

        // ---- peak meter: a fall with peak 821 LSB (3.20 g) ------------------
        sample(24'd60000, 3'd0);           // idle, ~0.96 g
        sample(24'd2000,  3'd1);           // armed, free fall
        sample(24'd674041, 3'd1);          // impact 821^2
        sample(24'd300000, 3'd2);          // settle
        sample(24'd65536, 3'd3);
        @(posedge clk); fpls <= 1'b1; @(posedge clk); fpls <= 1'b0;
        repeat (200) @(posedge clk);
        check12("peak", peak, 12'd821);
        check12("thr", thr, 12'd768);
        // a new run that is not reported must not change the shown values
        sample(24'd60000, 3'd0);
        sample(24'd900000, 3'd1);
        sample(24'd60000, 3'd0);
        repeat (200) @(posedge clk);
        check12("pk kept", peak, 12'd821);
        // non-square value: floor(sqrt(700000)) = 836; threshold 2.20 g = 563^2
        sample(24'd700000, 3'd1);
        usq = 24'd316969;
        @(posedge clk); fpls <= 1'b1; @(posedge clk); fpls <= 1'b0;
        repeat (200) @(posedge clk);
        check12("peak 2", peak, 12'd836);
        check12("thr 2", thr, 12'd563);
        // back to the 3.20 g / 3.00 g pair for the screens
        sample(24'd0, 3'd0);
        sample(24'd674041, 3'd1);
        usq = 24'd589824;
        @(posedge clk); fpls <= 1'b1; @(posedge clk); fpls <= 1'b0;
        repeat (200) @(posedge clk);

        // ---- ASK screen and buzzer ------------------------------------------
        st = 2'd1;
        count_sig(1000);
        if (hi_cnt < 95 || hi_cnt > 105) begin
            errors = errors + 1; $display("FAIL: ASK beep %0d clocks high per period, expected ~100", hi_cnt);
        end else $display("ok  : ASK beep %0d clocks per 1000", hi_cnt);
        frames(2);
        expect_screen("ARE YOU OK?  09s", "PK3.20g TH3.00g ");
        mute = 1'b1;
        repeat (2) @(posedge clk);         // 1-clock mute register in buz_alarm
        count_sig(2000);
        if (hi_cnt != 0) begin errors = errors + 1; $display("FAIL: muted buzzer high %0d clocks", hi_cnt); end
        else $display("ok  : muted buzzer silent");
        mute = 1'b0;

        // ---- ALARM (fall) ---------------------------------------------------
        st = 2'd2;
        count_sig(400);
        if (hi_cnt < 195 || hi_cnt > 205) begin
            errors = errors + 1; $display("FAIL: ALARM %0d clocks high per 400, expected ~200", hi_cnt);
        end else $display("ok  : ALARM %0d clocks high per 400", hi_cnt);
        frames(2);
        expect_screen("ALARM: FALL!    ", "PK3.20g TH3.00g ");

        // ---- desync: one extra E pulse, must recover within two refreshes ----
        wait (u_scr.lidx == 6'd12);
        @(negedge e);
        #2 force u_scr.lcd_e_o = 1'b1; #3 release u_scr.lcd_e_o;   // short glitch inside the hold time
        @(posedge u_scr.ldrv_done);
        if (mode8 || !have_hi) begin
            errors = errors + 1; $display("FAIL: extra E pulse did not desync the model");
        end else $display("ok  : model desynchronized by the extra E pulse");
        frames(2);
        if (row(0) == "ALARM: FALL!    ")
            $display("note: screen still correct without resync (desync landed harmlessly)");
        else
            $display("ok  : screen garbled after desync, no automatic resync");
        @(posedge clk) rsync = 1'b1;          // BTN2 pulse
        @(posedge clk) rsync = 1'b0;
        frames(3);
        expect_screen("ALARM: FALL!    ", "PK3.20g TH3.00g ");
        // the init sequence must not repeat without a request
        wait (u_scr.lidx == 6'd8 && u_scr.lstate == 2'd1);
        frames(2);
        if (u_scr.sync_req) begin errors = errors + 1; $display("FAIL: sync_req stuck"); end

        // ---- ALARM (SOS) and back to normal --------------------------------
        sos = 1'b1;
        frames(2);
        expect_screen("ALARM: SOS!     ", "PRESS BTN0=CLEAR");
        st = 2'd0; sos = 1'b0;
        repeat (4) @(posedge clk);         // 2-clock output pipeline
        count_sig(500);
        if (hi_cnt != 0) begin errors = errors + 1; $display("FAIL: buzzer on in normal state"); end
        else $display("ok  : buzzer silent in normal state");
        frames(2);
        expect_screen("X+0.51 Y-0.03   ", "Z-0.93 A   33.5C");

        if (inits != 2) begin
            errors = errors + 1; $display("FAIL: %0d init sequences, expected 2 (power-up + BTN2)", inits);
        end else $display("ok  : init sequence only at power-up and on BTN2");
        if (errors == 0) $display("TB PASS");
        else             $display("TB FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #20_000_000;
        $display("TB FAIL (timeout)");
        $finish;
    end
endmodule
