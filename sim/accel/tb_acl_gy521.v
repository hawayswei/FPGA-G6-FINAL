// -----------------------------------------------------------------------------
// Module : tb_acl_gy521
// Owner  : integrator (simulation only)
// Purpose: Self-checking testbench for acl_gy521 (GY-521 front end of the
//          main project) with the MPU-6050 I2C slave model.
//          Checks: dev_ok after start-up, WHO_AM_I = 0x68, wake-up write,
//          +-8 g range write, one-clock data_valid_o at the sample period,
//          scaling 4096 LSB/g -> 256 LSB/g (arithmetic shift, sign kept),
//          values follow the sensor, recovery after the sensor disappears.
//          Prints "TB PASS" or "TB FAIL (n errors)".
// Clock  : 125 MHz generated here
// Reset  : rst_n driven here
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_acl_gy521;
    localparam SAMPLE = 5000;

    reg  clk   = 1'b0;
    reg  rst_n = 1'b0;
    tri1 scl;
    tri1 sda;
    wire scl_low, sda_low;
    assign scl = scl_low ? 1'b0 : 1'bz;
    assign sda = sda_low ? 1'b0 : 1'bz;

    wire signed [15:0] ax, ay, az;
    wire               dv, ok;
    wire [7:0]         who;

    always #4 clk = ~clk;

    acl_gy521 #(
        .QTR_CYC    (8),
        .PWR_CYC    (200),
        .RETRY_CYC  (500),
        .SAMPLE_CYC (SAMPLE)
    ) dut (
        .clk_i        (clk),
        .rst_n_i      (rst_n),
        .scl_i        (scl),
        .sda_i        (sda),
        .scl_low_o    (scl_low),
        .sda_low_o    (sda_low),
        .accel_x_o    (ax),
        .accel_y_o    (ay),
        .accel_z_o    (az),
        .data_valid_o (dv),
        .dev_ok_o     (ok),
        .who_o        (who)
    );

    mpu6050_model #(.ADDR(7'h68), .WHO(8'h68)) mpu (
        .scl_io (scl),
        .sda_io (sda)
    );

    integer errors = 0;
    integer n_valid = 0;
    integer last_t  = 0;
    integer period  = 0;
    reg     dv_d    = 1'b0;

    // count strobes, measure the period, check the strobe is one clock wide
    always @(posedge clk) begin
        dv_d <= dv;
        if (dv && dv_d) begin
            errors = errors + 1;
            $display("FAIL: data_valid_o longer than one clock at %0t", $time);
        end
        if (dv) begin
            n_valid = n_valid + 1;
            if (last_t != 0) period = ($time - last_t) / 8;
            last_t = $time;
        end
    end

    task check16;
        input [8*8-1:0]    name;
        input signed [15:0] got;
        input signed [15:0] exp;
        begin
            if (got !== exp) begin
                errors = errors + 1;
                $display("FAIL: %0s = %0d, expected %0d", name, got, exp);
            end else
                $display("ok  : %0s = %0d", name, got);
        end
    endtask

    task wait_samples;
        input integer n;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) @(posedge dv);
            @(posedge clk);
        end
    endtask

    initial begin
        mpu.set_accel(16'h1000, 16'hF000, 16'h07FF);   // +1 g, -1 g, 2047
        repeat (10) @(posedge clk);
        rst_n = 1'b1;

        // ---- start-up --------------------------------------------------
        wait_samples(3);
        if (!ok)            begin errors = errors + 1; $display("FAIL: dev_ok_o = 0"); end
        if (who !== 8'h68)  begin errors = errors + 1; $display("FAIL: WHO_AM_I = %h", who); end
        if (mpu.regs[7'h6B] !== 8'h00) begin errors = errors + 1; $display("FAIL: PWR_MGMT_1 = %h", mpu.regs[7'h6B]); end
        if (mpu.regs[7'h1C] !== 8'h10) begin errors = errors + 1; $display("FAIL: ACCEL_CONFIG = %h", mpu.regs[7'h1C]); end
        if (period != SAMPLE) begin errors = errors + 1; $display("FAIL: sample period %0d clocks, expected %0d", period, SAMPLE); end
        else $display("ok  : sample period %0d clocks", period);

        // ---- scaling ---------------------------------------------------
        check16("x +1g", ax, 16'sd256);
        check16("y -1g", ay, -16'sd256);
        check16("z 2047", az, 16'sd127);

        // full range and sign of small negative values
        mpu.set_accel(16'h7FFF, 16'h8000, 16'hFFFF);
        wait_samples(2);
        check16("x max", ax, 16'sd2047);
        check16("y min", ay, -16'sd2048);
        check16("z -1", az, -16'sd1);

        // a typical impact: 3.5 g on x, 0.2 g on y, -0.5 g on z
        mpu.set_accel(16'd14336, 16'd819, -16'sd2048);
        wait_samples(2);
        check16("x 3.5g", ax, 16'sd896);
        check16("y 0.2g", ay, 16'sd51);
        check16("z -.5g", az, -16'sd128);

        // ---- sensor unplugged, then back --------------------------------
        mpu.enable = 1'b0;
        repeat (3 * SAMPLE) @(posedge clk);
        if (ok) begin errors = errors + 1; $display("FAIL: dev_ok_o still 1 with no sensor"); end
        else $display("ok  : dev_ok_o = 0 with no sensor");
        mpu.enable = 1'b1;
        mpu.regs[7'h6B] = 8'h40;                     // chip restarted asleep
        mpu.set_accel(16'h0000, 16'h0000, 16'h1000);
        wait_samples(3);
        if (!ok) begin errors = errors + 1; $display("FAIL: no recovery"); end
        check16("z after", az, 16'sd256);

        if (errors == 0) $display("TB PASS (%0d samples)", n_valid);
        else             $display("TB FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #50_000_000;
        $display("TB FAIL (timeout)");
        $finish;
    end
endmodule
