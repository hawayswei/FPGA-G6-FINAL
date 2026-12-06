// -----------------------------------------------------------------------------
// Module : acl_mpu6050_6axis
// Owner  : integrator
// Purpose: MPU-6050 (GY-521) six-axis reader over I2C: accelerometer X/Y/Z,
//          gyroscope X/Y/Z and the die temperature. Based on
//          acl_mpu6050_reader (accelerometer only, verified on the board
//          2026-11-30); the I2C engine acl_i2c_master is shared.
//          NOT YET USED in guardian_top and NOT YET TESTED ON THE BOARD
//          (2026-12-06: written and simulated only).
//          Sequence:
//            1. wait PWR_CYC after reset (MPU-6050 start-up)
//            2. bus clear: 9 SCL clocks with SDA released, then STOP
//            3. read WHO_AM_I (0x75) -> who_o (0x68 for an MPU-6050)
//            4. write PWR_MGMT_1   (0x6B) = 0x01 (leave sleep, clock = gyro X
//                                                 PLL, recommended by the
//                                                 datasheet when the gyro is used)
//            5. write ACCEL_CONFIG (0x1C) = ACCEL_FS << 3
//            6. write GYRO_CONFIG  (0x1B) = GYRO_FS  << 3
//            7. write CONFIG       (0x1A) = DLPF_CFG (digital low-pass filter)
//            8. every SAMPLE_CYC clocks: burst-read 0x3B..0x48 (14 bytes)
//                 ACCEL_X/Y/Z, TEMP, GYRO_X/Y/Z, each 16-bit big endian,
//               output them with a one-clock sample_valid_o strobe.
//               All seven values come from the same burst, so they belong
//               to the same sample.
//          Any NACK or a line stuck low before a START: valid_o = 0, wait
//          RETRY_CYC, start again at 2 (re-wakes the chip after a re-plug).
//
//          Scales (MPU-6050 datasheet, register map rev 4.2):
//            ACCEL_FS : 0 = +-2 g  (16384 LSB/g), 1 = +-4 g  (8192 LSB/g),
//                       2 = +-8 g  (4096 LSB/g),  3 = +-16 g (2048 LSB/g)
//            GYRO_FS  : 0 = +-250 dps (131 LSB/dps), 1 = +-500 dps (65.5),
//                       2 = +-1000 dps (32.8),       3 = +-2000 dps (16.4)
//            temperature in degC = temp_o / 340 + 36.53 (die temperature,
//            not body temperature)
//            DLPF_CFG : 0 = off (accel 260 Hz / gyro 256 Hz bandwidth) ...
//                       6 = 5 Hz. With DLPF_CFG = 0 the gyro output rate is
//                       8 kHz, otherwise 1 kHz; we simply poll.
//          SAMPLE_CYC = 1_250_000 -> 100 Hz at 125 MHz. One burst read is
//          about 17 bytes x 9 bits at 100 kHz = 1.6 ms, so SAMPLE_CYC must
//          stay above ~250_000 (500 Hz). The sample period is set by a
//          free-running timer and does not depend on the transaction length.
//          SCL/SDA: scl_low_o / sda_low_o = 1 means "pull low"; the top level
//          must turn this into 0 / Z (open-drain), never a driven 1.
// Clock  : clk_i 125 MHz
// Reset  : rst_n_i synchronous, active low
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module acl_mpu6050_6axis #(
    parameter [6:0] I2C_ADDR   = 7'h68,       // AD0 open / low
    parameter [1:0] ACCEL_FS   = 2'd2,        // +-8 g, 4096 LSB/g
    parameter [1:0] GYRO_FS    = 2'd3,        // +-2000 dps, 16.4 LSB/dps
    parameter [2:0] DLPF_CFG   = 3'd0,        // low-pass filter off (reset value)
    parameter       QTR_CYC    = 313,         // 1/4 SCL period: 99.8 kHz
    parameter       PWR_CYC    = 12_500_000,  // 100 ms start-up wait
    parameter       RETRY_CYC  = 12_500_000,  // 100 ms wait after a failure
    parameter       SAMPLE_CYC = 1_250_000    // 100 Hz
) (
    input  wire               clk_i,
    input  wire               rst_n_i,
    input  wire               scl_i,          // raw pin levels
    input  wire               sda_i,
    output wire               scl_low_o,
    output wire               sda_low_o,
    output reg  signed [15:0] ax_o           = 16'sd0,   // raw, ACCEL_FS scale
    output reg  signed [15:0] ay_o           = 16'sd0,
    output reg  signed [15:0] az_o           = 16'sd0,
    output reg  signed [15:0] gx_o           = 16'sd0,   // raw, GYRO_FS scale
    output reg  signed [15:0] gy_o           = 16'sd0,
    output reg  signed [15:0] gz_o           = 16'sd0,
    output reg  signed [15:0] temp_o         = 16'sd0,   // raw die temperature
    output reg                sample_valid_o = 1'b0,  // one clock per sample
    output reg                valid_o        = 1'b0,  // outputs are live
    output reg  [7:0]         who_o          = 8'h00,
    output reg                who_seen_o     = 1'b0,
    output reg                nack_o         = 1'b0,  // last attempt NACKed
    output reg                stuck_o        = 1'b0   // line low when idle
);
    // ---------------- line synchronizers ----------------
    reg [1:0] scl_ff = 2'b11;
    reg [1:0] sda_ff = 2'b11;
    always @(posedge clk_i) begin
        scl_ff <= {scl_ff[0], scl_i};
        sda_ff <= {sda_ff[0], sda_i};
    end
    wire bus_idle = scl_ff[1] & sda_ff[1];

    // ---------------- sample timer ----------------
    reg [23:0] smp_cnt  = 24'd0;
    reg        smp_pend = 1'b0;
    reg        smp_take;
    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            smp_cnt  <= 24'd0;
            smp_pend <= 1'b0;
        end else begin
            if (smp_cnt == SAMPLE_CYC - 1) begin
                smp_cnt  <= 24'd0;
                smp_pend <= 1'b1;
            end else begin
                smp_cnt <= smp_cnt + 24'd1;
                if (smp_take) smp_pend <= 1'b0;
            end
        end
    end

    // ---------------- I2C operation table ----------------
    // idx 0      : bus clear (read 9 clocks, NACK, STOP)
    // idx 1..4   : WHO_AM_I     S AW 0x75 Sr AR [data] NACK P
    // idx 5..7   : PWR_MGMT_1   S AW 0x6B 0x01 P
    // idx 8..10  : ACCEL_CONFIG S AW 0x1C (ACCEL_FS << 3) P
    // idx 11..13 : GYRO_CONFIG  S AW 0x1B (GYRO_FS << 3) P
    // idx 14..16 : CONFIG       S AW 0x1A DLPF_CFG P
    // idx 17..33 : data         S AW 0x3B Sr AR [14 bytes, last NACK] P
    localparam [5:0] IDX_CHECK1 = 6'd1;
    localparam [5:0] IDX_WHO    = 6'd4;
    localparam [5:0] IDX_LOOP   = 6'd17;
    localparam [5:0] IDX_DATA0  = 6'd20;
    localparam [5:0] IDX_LAST   = 6'd33;

    wire [7:0] addr_w = {I2C_ADDR, 1'b0};
    wire [7:0] addr_r = {I2C_ADDR, 1'b1};

    reg  [5:0] idx = 6'd0;
    reg        op_start;
    reg        op_stop;
    reg        op_rd;
    reg        op_ack;
    reg  [7:0] op_data;

    always @(*) begin
        op_start = 1'b0;
        op_stop  = 1'b0;
        op_rd    = 1'b0;
        op_ack   = 1'b0;
        op_data  = 8'h00;
        case (idx)
            6'd0:  begin op_rd = 1'b1; op_stop = 1'b1; end
            6'd1:  begin op_start = 1'b1; op_data = addr_w; end
            6'd2:  op_data = 8'h75;
            6'd3:  begin op_start = 1'b1; op_data = addr_r; end
            6'd4:  begin op_rd = 1'b1; op_stop = 1'b1; end
            6'd5:  begin op_start = 1'b1; op_data = addr_w; end
            6'd6:  op_data = 8'h6B;
            6'd7:  begin op_data = 8'h01; op_stop = 1'b1; end
            6'd8:  begin op_start = 1'b1; op_data = addr_w; end
            6'd9:  op_data = 8'h1C;
            6'd10: begin op_data = {3'b000, ACCEL_FS, 3'b000}; op_stop = 1'b1; end
            6'd11: begin op_start = 1'b1; op_data = addr_w; end
            6'd12: op_data = 8'h1B;
            6'd13: begin op_data = {3'b000, GYRO_FS, 3'b000}; op_stop = 1'b1; end
            6'd14: begin op_start = 1'b1; op_data = addr_w; end
            6'd15: op_data = 8'h1A;
            6'd16: begin op_data = {5'b00000, DLPF_CFG}; op_stop = 1'b1; end
            6'd17: begin op_start = 1'b1; op_data = addr_w; end
            6'd18: op_data = 8'h3B;
            6'd19: begin op_start = 1'b1; op_data = addr_r; end
            6'd33: begin op_rd = 1'b1; op_stop = 1'b1; end
            default: begin op_rd = 1'b1; op_ack = 1'b1; end   // 20..32
        endcase
    end

    // ---------------- sequencer ----------------
    localparam [2:0] M_PWR   = 3'd0,
                     M_CHECK = 3'd1,
                     M_SEND  = 3'd2,
                     M_BUSY  = 3'd3,
                     M_WAIT  = 3'd4,
                     M_RETRY = 3'd5;

    reg  [2:0]   mstate   = M_PWR;
    reg  [23:0]  wait_cnt = 24'd0;
    reg          send     = 1'b0;
    reg  [103:0] rbuf     = 104'd0;     // first 13 data bytes, oldest at the top
    wire         m_busy;
    wire         m_done;
    wire         m_nack;
    wire [7:0]   m_rdata;

    always @(*) smp_take = (mstate == M_WAIT) && smp_pend;

    always @(posedge clk_i) begin
        send           <= 1'b0;
        sample_valid_o <= 1'b0;
        if (!rst_n_i) begin
            mstate     <= M_PWR;
            wait_cnt   <= 24'd0;
            idx        <= 6'd0;
            who_o      <= 8'h00;
            who_seen_o <= 1'b0;
            nack_o     <= 1'b0;
            stuck_o    <= 1'b0;
            valid_o    <= 1'b0;
            ax_o       <= 16'sd0;
            ay_o       <= 16'sd0;
            az_o       <= 16'sd0;
            gx_o       <= 16'sd0;
            gy_o       <= 16'sd0;
            gz_o       <= 16'sd0;
            temp_o     <= 16'sd0;
        end else begin
            case (mstate)
                M_PWR: begin
                    if (wait_cnt == PWR_CYC - 1) begin
                        wait_cnt <= 24'd0;
                        idx      <= 6'd0;
                        mstate   <= M_SEND;
                    end else begin
                        wait_cnt <= wait_cnt + 24'd1;
                    end
                end
                // both lines must be high (released) before a fresh START
                M_CHECK: begin
                    if (bus_idle) begin
                        mstate <= M_SEND;
                    end else begin
                        stuck_o <= 1'b1;
                        valid_o <= 1'b0;
                        mstate  <= M_RETRY;
                    end
                end
                M_SEND: begin
                    send   <= 1'b1;
                    mstate <= M_BUSY;
                end
                M_BUSY: begin
                    if (m_done) begin
                        if (m_nack) begin
                            nack_o  <= 1'b1;
                            valid_o <= 1'b0;
                            mstate  <= M_RETRY;
                        end else if (idx == IDX_LAST) begin
                            // bytes 0x3B..0x47 are in rbuf, 0x48 is m_rdata
                            ax_o           <= rbuf[103:88];
                            ay_o           <= rbuf[87:72];
                            az_o           <= rbuf[71:56];
                            temp_o         <= rbuf[55:40];
                            gx_o           <= rbuf[39:24];
                            gy_o           <= rbuf[23:8];
                            gz_o           <= {rbuf[7:0], m_rdata};
                            sample_valid_o <= 1'b1;
                            valid_o        <= 1'b1;
                            nack_o         <= 1'b0;
                            stuck_o        <= 1'b0;
                            idx            <= IDX_LOOP;
                            mstate         <= M_WAIT;
                        end else begin
                            if (idx == IDX_WHO) begin
                                who_o      <= m_rdata;
                                who_seen_o <= 1'b1;
                            end
                            if (idx >= IDX_DATA0)
                                rbuf <= {rbuf[95:0], m_rdata};
                            idx <= idx + 6'd1;
                            if (idx + 6'd1 == IDX_CHECK1)
                                mstate <= M_CHECK;
                            else if (idx + 6'd1 == IDX_LOOP)
                                mstate <= M_WAIT;
                            else
                                mstate <= M_SEND;
                        end
                    end
                end
                // wait for the next sample tick
                M_WAIT: begin
                    if (smp_pend) mstate <= M_CHECK;
                end
                M_RETRY: begin
                    if (wait_cnt == RETRY_CYC - 1) begin
                        wait_cnt <= 24'd0;
                        idx      <= 6'd0;
                        mstate   <= M_SEND;
                    end else begin
                        wait_cnt <= wait_cnt + 24'd1;
                    end
                end
                default: mstate <= M_PWR;
            endcase
        end
    end

    acl_i2c_master #(.QTR_CYC(QTR_CYC)) u_i2c (
        .clk_i     (clk_i),
        .rst_n_i   (rst_n_i),
        .send_i    (send),
        .start_i   (op_start),
        .stop_i    (op_stop),
        .rd_i      (op_rd),
        .ack_i     (op_ack),
        .data_i    (op_data),
        .sda_i     (sda_i),
        .busy_o    (m_busy),
        .done_o    (m_done),
        .nack_o    (m_nack),
        .rdata_o   (m_rdata),
        .scl_low_o (scl_low_o),
        .sda_low_o (sda_low_o)
    );
endmodule
