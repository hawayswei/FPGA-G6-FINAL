// -----------------------------------------------------------------------------
// Module : tb_acl_mpu6050_6axis
// Owner  : integrator (simulation only)
// Purpose: Self-checking testbench for acl_mpu6050_6axis with the MPU-6050
//          I2C slave model (sim/accel/mpu6050_model.v).
//          Checks: WHO_AM_I, configuration writes (PWR_MGMT_1, ACCEL_CONFIG,
//          GYRO_CONFIG, CONFIG), one-clock sample_valid_o at the sample
//          period, all seven values in the right order and sign, values
//          follow the sensor, recovery after the sensor disappears and comes
//          back asleep.
//          Prints "TB PASS" or "TB FAIL (n errors)".
// Clock  : 125 MHz generated here
// Reset  : rst_n driven here
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_acl_mpu6050_6axis;
    localparam SAMPLE = 6000;

    reg  clk   = 1'b0;
    reg  rst_n = 1'b0;
    tri1 scl;
    tri1 sda;
    wire scl_low, sda_low;
    assign scl = scl_low ? 1'b0 : 1'bz;
    assign sda = sda_low ? 1'b0 : 1'bz;

    wire signed [15:0] ax, ay, az, gx, gy, gz, tmp;
    wire               sv, live, who_seen, nack, stuck;
    wire [7:0]         who;

    always #4 clk = ~clk;

    acl_mpu6050_6axis #(
        .ACCEL_FS   (2'd2),
        .GYRO_FS    (2'd3),
        .DLPF_CFG   (3'd3),
        .QTR_CYC    (8),
        .PWR_CYC    (200),
        .RETRY_CYC  (500),
        .SAMPLE_CYC (SAMPLE)
    ) dut (
        .clk_i          (clk),
        .rst_n_i        (rst_n),
        .scl_i          (scl),
        .sda_i          (sda),
        .scl_low_o      (scl_low),
        .sda_low_o      (sda_low),
        .ax_o           (ax),
        .ay_o           (ay),
        .az_o           (az),
        .gx_o           (gx),
        .gy_o           (gy),
        .gz_o           (gz),
        .temp_o         (tmp),
        .sample_valid_o (sv),
        .valid_o        (live),
        .who_o          (who),
        .who_seen_o     (who_seen),
        .nack_o         (nack),
        .stuck_o        (stuck)
    );

    mpu6050_model #(.ADDR(7'h68), .WHO(8'h68)) mpu (
        .scl_io (scl),
        .sda_io (sda)
    );

    // load all 14 data registers 0x3B..0x48
    task set_all;
        input [15:0] x, y, z, t, a, b, c;
        begin
            mpu.regs[7'h3B] = x[15:8]; mpu.regs[7'h3C] = x[7:0];
            mpu.regs[7'h3D] = y[15:8]; mpu.regs[7'h3E] = y[7:0];
            mpu.regs[7'h3F] = z[15:8]; mpu.regs[7'h40] = z[7:0];
            mpu.regs[7'h41] = t[15:8]; mpu.regs[7'h42] = t[7:0];
            mpu.regs[7'h43] = a[15:8]; mpu.regs[7'h44] = a[7:0];
            mpu.regs[7'h45] = b[15:8]; mpu.regs[7'h46] = b[7:0];
            mpu.regs[7'h47] = c[15:8]; mpu.regs[7'h48] = c[7:0];
        end
    endtask

    integer errors  = 0;
    integer n_valid = 0;
    integer last_t  = 0;
    integer period  = 0;
    reg     sv_d    = 1'b0;

    always @(posedge clk) begin
        sv_d <= sv;
        if (sv && sv_d) begin
            errors = errors + 1;
            $display("FAIL: sample_valid_o longer than one clock at %0t", $time);
        end
        if (sv) begin
            n_valid = n_valid + 1;
            if (last_t != 0) period = ($time - last_t) / 8;
            last_t = $time;
        end
    end

    task check16;
        input [8*8-1:0]     name;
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

    task check8;
        input [8*16-1:0] name;
        input [7:0]      got;
        input [7:0]      exp;
        begin
            if (got !== exp) begin
                errors = errors + 1;
                $display("FAIL: %0s = %h, expected %h", name, got, exp);
            end else
                $display("ok  : %0s = %h", name, got);
        end
    endtask

    task wait_samples;
        input integer n;
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) @(posedge sv);
            @(posedge clk);
        end
    endtask

    task check_all;
        input signed [15:0] x, y, z, t, a, b, c;
        begin
            check16("ax", ax, x);  check16("ay", ay, y);  check16("az", az, z);
            check16("temp", tmp, t);
            check16("gx", gx, a);  check16("gy", gy, b);  check16("gz", gz, c);
        end
    endtask

    initial begin
        // +1 g, -1 g, +0.5 g (4096 LSB/g); temp raw -1360 (= 32.53 C);
        // gyro +100, -100, +2000 dps at 16.4 LSB/dps (1640, -1640, 32767 max)
        set_all(16'h1000, 16'hF000, 16'h0800, -16'sd1360, 16'd1640, -16'sd1640, 16'h7FFF);
        repeat (10) @(posedge clk);
        rst_n = 1'b1;

        // ---- start-up and configuration ---------------------------------
        wait_samples(3);
        if (!live)     begin errors = errors + 1; $display("FAIL: valid_o = 0"); end
        check8("WHO_AM_I",     who,             8'h68);
        check8("PWR_MGMT_1",   mpu.regs[7'h6B], 8'h01);
        check8("ACCEL_CONFIG", mpu.regs[7'h1C], 8'h10);
        check8("GYRO_CONFIG",  mpu.regs[7'h1B], 8'h18);
        check8("CONFIG",       mpu.regs[7'h1A], 8'h03);
        if (period != SAMPLE) begin errors = errors + 1; $display("FAIL: sample period %0d clocks, expected %0d", period, SAMPLE); end
        else $display("ok  : sample period %0d clocks", period);

        // ---- order and sign of all seven values ---------------------------
        check_all(16'sd4096, -16'sd4096, 16'sd2048, -16'sd1360, 16'sd1640, -16'sd1640, 16'sd32767);

        // extremes, distinct byte patterns so a byte swap would show
        set_all(16'h8000, 16'h7FFF, 16'hFFFF, 16'h1234, 16'hABCD, 16'h00FF, 16'hFF00);
        wait_samples(2);
        check_all(-16'sd32768, 16'sd32767, -16'sd1, 16'sh1234, 16'shABCD, 16'sh00FF, 16'shFF00);

        // ---- sensor unplugged, then back asleep ---------------------------
        mpu.enable = 1'b0;
        repeat (3 * SAMPLE) @(posedge clk);
        if (live) begin errors = errors + 1; $display("FAIL: valid_o still 1 with no sensor"); end
        else $display("ok  : valid_o = 0 with no sensor");
        mpu.enable = 1'b1;
        mpu.regs[7'h6B] = 8'h40;                     // chip restarted asleep
        set_all(16'h0000, 16'h0000, 16'h1000, 16'h0000, 16'h0010, 16'h0020, 16'h0030);
        wait_samples(3);
        if (!live) begin errors = errors + 1; $display("FAIL: no recovery"); end
        check_all(16'sd0, 16'sd0, 16'sd4096, 16'sd0, 16'sd16, 16'sd32, 16'sd48);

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
