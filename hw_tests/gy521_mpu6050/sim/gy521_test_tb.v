// -----------------------------------------------------------------------------
// Module : gy521_test_tb
// Owner  : integrator (simulation only)
// Purpose: Self-checking testbench for gy521_test_top with an MPU-6050 I2C
//          slave model (mpu6050_model) and a 1602A LCD capture model.
//          Checks: WHO_AM_I read with repeated START, PWR_MGMT_1 wake-up
//          write, ACCEL_CONFIG write, 100 Hz-style sample timer and
//          one-clock strobe, accelerometer burst read, tilt LEDs, dominant axis, status
//          view, hold switch, LCD text, recovery after NACK (device removed)
//          and after SDA stuck low.
//          Compile with -d CLONE to give the model WHO_AM_I = 0x70 (clone
//          chip): status must turn yellow and the LCD must show "??".
//          Prints "TB RESULT: PASS" or "TB RESULT: FAIL (n errors)".
// Clock  : 125 MHz generated here
// Reset  : none (power-on values)
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module gy521_test_tb;
`ifdef CLONE
    localparam [7:0] WHO_VAL = 8'h70;
`else
    localparam [7:0] WHO_VAL = 8'h68;
`endif

    reg        clk = 1'b0;
    reg  [3:0] btn = 4'd0;
    reg  [1:0] sw  = 2'd0;
    wire [3:0] led;
    wire       l4r, l4g, l4b, l5r, l5g, l5b;
    tri1       scl;
    tri1       sda;
    wire       lcd_rs, lcd_e;
    wire [3:0] lcd_d;
    reg        tb_sda_low = 1'b0;            // fault injection
    assign sda = tb_sda_low ? 1'b0 : 1'bz;

    always #4 clk = ~clk;

    gy521_test_top #(
        .QTR_CYC   (8),
        .PWR_CYC   (200),
        .RETRY_CYC (500),
        .SAMPLE_CYC(5000),
        .SEC_CYC   (10000),
        .LCD_PWR   (100),
        .LCD_INIT  (50),
        .LCD_WAIT  (20),
        .LCD_PHASE (2),
        .BLINK_BIT (6)
    ) dut (
        .sysclk_i (clk),
        .btn_i    (btn),
        .sw_i     (sw),
        .led_o    (led),
        .led4_r_o (l4r),
        .led4_g_o (l4g),
        .led4_b_o (l4b),
        .led5_r_o (l5r),
        .led5_g_o (l5g),
        .led5_b_o (l5b),
        .gy_scl_io(scl),
        .gy_sda_io(sda),
        .lcd_rs_o (lcd_rs),
        .lcd_e_o  (lcd_e),
        .lcd_d_o  (lcd_d)
    );

    mpu6050_model #(.ADDR(7'h68), .WHO(WHO_VAL)) mpu (
        .scl_io (scl),
        .sda_io (sda)
    );

    // ---------------- LCD capture (4-bit mode, latched on E falling) -------
    integer    nib_cnt = 0;
    reg        have_hi = 1'b0;
    reg  [3:0] hi_nib  = 4'd0;
    reg  [7:0] lbyte;
    reg  [6:0] ddr     = 7'd0;
    reg  [7:0] scr [0:127];
    integer    m;
    initial for (m = 0; m < 128; m = m + 1) scr[m] = 8'h20;

    always @(negedge lcd_e) begin
        if ($time == 0) begin
            // ignore the X -> 0 edge at time 0
        end else if (nib_cnt < 4) begin
            nib_cnt = nib_cnt + 1;
        end else if (!have_hi) begin
            hi_nib  = lcd_d;
            have_hi = 1'b1;
        end else begin
            have_hi = 1'b0;
            lbyte   = {hi_nib, lcd_d};
            if (!lcd_rs) begin
                if (lbyte[7]) ddr = lbyte[6:0];
            end else begin
                scr[ddr] = lbyte;
                ddr = ddr + 7'd1;
            end
        end
    end

    function [127:0] lcd_line;
        input [6:0] base;
        integer j;
        begin
            for (j = 0; j < 16; j = j + 1)
                lcd_line[8*(15-j) +: 8] = scr[base + j];
        end
    endfunction

    // ---------------- helpers ----------------
    integer errors = 0;
    integer checks = 0;

    task check;
        input        cond;
        input [8*48-1:0] msg;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("FAIL @%0t: %0s", $time, msg);
            end
        end
    endtask

    // wait for n completed accelerometer reads (with timeout)
    task wait_reads;
        input integer n;
        begin
            repeat (n) begin
                @(dut.rd_cnt or dut.nack_flag);
            end
        end
    endtask

    task wait_cycles;
        input integer n;
        begin
            repeat (n) @(posedge clk);
        end
    endtask

    // the LCD needs about 1200 cycles per refresh; wait for two
    task wait_lcd;
        begin
            wait_cycles(3000);
        end
    endtask

    reg [127:0] exp0, exp1;
    integer starts0, stops0;
    time    t_smp;

    initial begin
        // flat on the table, component side up: Z = +1 g
        mpu.set_accel(16'h0100, 16'hFF00, 16'h4000);

        $display("step 1 @%0t", $time); // ---- 1. first valid data ----
        wait (dut.valid === 1'b1);
        wait_reads(2);
        check(dut.who == WHO_VAL,               "WHO_AM_I value captured");
        check(mpu.regs[7'h6B] == 8'h00,         "PWR_MGMT_1 written to 0x00");
        check(dut.ax == 16'h0100,               "ax flat");
        check(dut.ay == 16'hFF00,               "ay flat");
        check(dut.az == 16'h4000,               "az flat");
        check(led == 4'b0000,                   "tilt LEDs off when flat");
        check(dut.dom_z && !dut.dom_neg,        "LD5 dominant +Z");
        check(mpu.starts >= 4,                  "repeated STARTs seen");
        check(mpu.regs[7'h1C] == 8'h10,         "ACCEL_CONFIG = +-8 g");
        check($signed(dut.u_rd.az_o) == 16384,  "az_o signed output");
        // sample period: SAMPLE_CYC = 5000 clocks = 40 us
        @(posedge dut.smp); t_smp = $time;
        @(posedge dut.smp);
        check($time - t_smp == 40000,           "sample period = SAMPLE_CYC");
        if ($time - t_smp != 40000)
            $display("sample period %0t", $time - t_smp);
        check(dut.u_rd.sample_valid_o == 1'b1,  "strobe high one clock");
        @(posedge clk); #1;
        check(dut.u_rd.sample_valid_o == 1'b0,  "strobe is one clock");
`ifdef CLONE
        check(dut.st_yellow && !dut.st_green,   "LD4 yellow for clone ID");
`else
        check(dut.st_green && !dut.st_yellow,   "LD4 green for 0x68");
`endif
        check(!dut.st_red && !dut.st_blue,      "LD4 no red/blue");

        // one accel transaction = 2 STARTs, 1 STOP, 6 data bytes
        starts0 = mpu.starts;
        stops0  = mpu.stops;
        wait_reads(3);
        check(mpu.starts - starts0 == 6,        "2 STARTs per accel read");
        check(mpu.stops - stops0 == 3,          "1 STOP per accel read");

        $display("step 2 @%0t", $time); // ---- 2. tilt +X ----
        mpu.set_accel(16'h3000, 16'h0000, 16'h2C00);
        wait_reads(2);
        check(led == 4'b0001,                   "tilt +X -> LED0");
        check(dut.dom_x && !dut.dom_neg,        "LD5 dominant +X");

        $display("step 3 @%0t", $time); // ---- 3. tilt -X and +Y ----
        mpu.set_accel(16'hD000, 16'h2000, 16'h1000);
        wait_reads(2);
        check(led == 4'b0110,                   "tilt -X +Y -> LED1, LED2");
        check(dut.dom_x && dut.dom_neg,         "LD5 dominant -X");

        $display("step 4 @%0t", $time); // ---- 4. -Y dominant ----
        mpu.set_accel(16'h0000, 16'hC000, 16'h0000);
        wait_reads(2);
        check(led == 4'b1000,                   "tilt -Y -> LED3");
        check(dut.dom_y && dut.dom_neg,         "LD5 dominant -Y");

        $display("step 5 @%0t", $time); // ---- 5. LCD text ----
        mpu.set_accel(16'hD000, 16'h2000, 16'h4000);
        wait_reads(2);
        wait_lcd;
        exp0 = "X=D000  Y=2000  ";
`ifdef CLONE
        exp1 = "Z=4000  ID=70 ??";
`else
        exp1 = "Z=4000  ID=68 OK";
`endif
        check(lcd_line(7'h00) == exp0,          "LCD line 1");
        check(lcd_line(7'h40) == exp1,          "LCD line 2");
        if (lcd_line(7'h00) != exp0 || lcd_line(7'h40) != exp1)
            $display("LCD shows \"%0s\" / \"%0s\"",
                     lcd_line(7'h00), lcd_line(7'h40));

        $display("step 6 @%0t", $time); // ---- 6. status view ----
        sw[0] = 1'b1;
        wait_cycles(10);
        check(led[0] == (WHO_VAL == 8'h68),     "status LED0 = WHO ok");
        check(led[2] == 1'b0,                   "status LED2 = no error");
        sw[0] = 1'b0;

        $display("step 7 @%0t", $time); // ---- 7. hold ----
        sw[1] = 1'b1;
        wait_cycles(10);
        mpu.set_accel(16'h1111, 16'h2222, 16'h3333);
        wait_reads(2);
        check(dut.ax == 16'hD000,               "hold freezes ax");
        sw[1] = 1'b0;
        wait_cycles(10);
        wait_reads(2);
        check(dut.ax == 16'h1111,               "release hold updates ax");

        $display("step 8 @%0t", $time); // ---- 8. device removed: NACK, red, recovery ----
        mpu.enable = 1'b0;
        wait (dut.nack_flag === 1'b1);
        wait_cycles(10);
        check(dut.st_red,                       "LD4 red on NACK");
        check(!dut.valid && led == 4'b0000,     "no data after NACK");
        sw[0] = 1'b1;
        wait_cycles(10);
        check(led[2] == 1'b1,                   "status LED2 = NACK");
        sw[0] = 1'b0;
        mpu.enable = 1'b1;
        wait (dut.valid === 1'b1);
        wait_reads(1);
        check(!dut.st_red && dut.ax == 16'h1111, "recovered after NACK");

        $display("step 9 @%0t", $time); // ---- 9. SDA stuck low: blue, recovery ----
        wait (dut.u_rd.mstate == 3'd4);        // M_WAIT: bus idle
        tb_sda_low = 1'b1;
        wait (dut.stuck === 1'b1);
        wait_cycles(10);
        check(dut.st_blue && !dut.st_red,       "LD4 blue on stuck SDA");
        tb_sda_low = 1'b0;
        wait (dut.valid === 1'b1);
        wait_reads(1);
        check(!dut.st_blue,                     "recovered after stuck SDA");

        if (errors == 0)
            $display("TB RESULT: PASS (WHO_AM_I model=%h, %0d checks, starts=%0d stops=%0d rd_bytes=%0d)",
                     WHO_VAL, checks, mpu.starts, mpu.stops, mpu.rd_bytes);
        else
            $display("TB RESULT: FAIL (%0d errors of %0d checks)", errors, checks);
        $finish;
    end

    // global timeout
    initial begin
        #20_000_000;
        $display("TB RESULT: FAIL (timeout, %0d errors so far)", errors);
        $finish;
    end
endmodule
