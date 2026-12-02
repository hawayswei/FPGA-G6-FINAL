// -----------------------------------------------------------------------------
// Module : acl_gy521
// Owner  : integrator
// Purpose: Accelerometer front end of the main project: GY-521 (MPU-6050)
//          on I2C, replacing the Pmod ACL2 (ADXL362) since 2026-11-30.
//          - acl_mpu6050_reader runs the I2C bus (+-8 g, 4096 LSB/g, 100 Hz).
//          - The raw values are divided by 16 (arithmetic shift right by 4)
//            -> 256 LSB/g, range -2048..+2047. This matches the old ADXL362
//            scale (about 250 LSB/g, 12-bit range) within 2.4 %, so
//            rtl/fall/, tools/fall_model.py and the test vectors keep working
//            without new thresholds.
//          - Output interface is the same as the old acl_adxl362_ctrl:
//            accel_x/y/z_o (signed 16-bit), data_valid_o (one clock per
//            sample), dev_ok_o (sensor answers and data is live).
//          SCL/SDA are open drain: the top level writes
//            assign pin = low ? 1'b0 : 1'bz;
// Clock  : clk_i 125 MHz
// Reset  : rst_n_i synchronous, active low
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module acl_gy521 #(
    parameter [6:0] I2C_ADDR   = 7'h68,
    parameter       QTR_CYC    = 313,          // 99.8 kHz SCL
    parameter       PWR_CYC    = 12_500_000,   // 100 ms start-up wait
    parameter       RETRY_CYC  = 12_500_000,   // 100 ms wait after a failure
    parameter       SAMPLE_CYC = 1_250_000     // 100 Hz
) (
    input  wire               clk_i,
    input  wire               rst_n_i,
    input  wire               scl_i,           // raw pin levels
    input  wire               sda_i,
    output wire               scl_low_o,       // 1 = pull the line low
    output wire               sda_low_o,
    output reg  signed [15:0] accel_x_o    = 16'sd0,
    output reg  signed [15:0] accel_y_o    = 16'sd0,
    output reg  signed [15:0] accel_z_o    = 16'sd0,
    output reg                data_valid_o = 1'b0,
    output wire               dev_ok_o,
    output wire [7:0]         who_o
);
    wire signed [15:0] ax, ay, az;
    wire               smp_valid, live, who_seen, nack, stuck;

    acl_mpu6050_reader #(
        .I2C_ADDR   (I2C_ADDR),
        .ACCEL_FS   (2'd2),                    // +-8 g
        .QTR_CYC    (QTR_CYC),
        .PWR_CYC    (PWR_CYC),
        .RETRY_CYC  (RETRY_CYC),
        .SAMPLE_CYC (SAMPLE_CYC)
    ) u_reader (
        .clk_i          (clk_i),
        .rst_n_i        (rst_n_i),
        .scl_i          (scl_i),
        .sda_i          (sda_i),
        .scl_low_o      (scl_low_o),
        .sda_low_o      (sda_low_o),
        .ax_o           (ax),
        .ay_o           (ay),
        .az_o           (az),
        .sample_valid_o (smp_valid),
        .valid_o        (live),
        .who_o          (who_o),
        .who_seen_o     (who_seen),
        .nack_o         (nack),
        .stuck_o        (stuck)
    );

    // 4096 LSB/g -> 256 LSB/g; registered so the three axes and the strobe
    // stay aligned (all one clock after the reader's sample_valid_o)
    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            accel_x_o    <= 16'sd0;
            accel_y_o    <= 16'sd0;
            accel_z_o    <= 16'sd0;
            data_valid_o <= 1'b0;
        end else begin
            data_valid_o <= smp_valid;
            if (smp_valid) begin
                accel_x_o <= ax >>> 4;
                accel_y_o <= ay >>> 4;
                accel_z_o <= az >>> 4;
            end
        end
    end

    assign dev_ok_o = live;
endmodule
