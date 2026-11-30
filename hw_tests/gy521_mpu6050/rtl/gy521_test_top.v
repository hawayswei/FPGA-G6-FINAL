// -----------------------------------------------------------------------------
// Module : gy521_test_top
// Owner  : integrator (hardware compatibility test, not part of guardian_top)
// Purpose: Stand-alone test of a GY-521 module (MPU-6050 accelerometer and
//          gyroscope, I2C address 0x68 with AD0 open/low) on a PYNQ-Z2.
//          The I2C work is done by gy521_accel_reader (reusable module):
//          bus clear, WHO_AM_I (0x75, expected 0x68), PWR_MGMT_1 = 0x00,
//          ACCEL_CONFIG = ACCEL_FS << 3, then a burst read of 0x3B..0x40
//          every SAMPLE_CYC clocks (100 Hz). Any NACK or a bus line stuck
//          low: wait 100 ms and start again.
//          Default range +-8 g = 4096 LSB/g (same range as the ADXL362 setup
//          of the main project), so 1 g reads as 0x1000.
//
//          led_o, sw_i[0] = 0 (tilt view, default):
//            led_o[0] = X > +TILT_TH   led_o[1] = X < -TILT_TH
//            led_o[2] = Y > +TILT_TH   led_o[3] = Y < -TILT_TH
//            (module flat on the table: all four off)
//          led_o, sw_i[0] = 1 (status view):
//            led_o[0] = WHO_AM_I read back 0x68
//            led_o[1] = heartbeat (toggles every second)
//            led_o[2] = last attempt failed (NACK or bus stuck)
//            led_o[3] = toggles every 32 accelerometer reads (data streams)
//          RGB LD4 = status: off = not finished yet, green = WHO_AM_I 0x68
//            and data streaming, yellow = chip answers but WHO_AM_I is not
//            0x68 (clone chip; data is still read), red = NACK (no device
//            answered: wiring, power, address), blue = SCL or SDA stuck low
//            while the bus should be idle (missing pull-up, short to GND)
//          RGB LD5 = axis with the largest |acceleration| (the one gravity
//            points along): red = X, green = Y, blue = Z; steady = positive,
//            blinking = negative; off = no valid data
//          sw_i[1] = 1 : hold (freeze the shown values)
//          btn_i[0]    : restart (reset everything, re-run the sequence)
//          Optional 1602A LCD on AR8..AR13 (same wiring as hw_tests/lcd1602):
//            line 1 "X=hhhh  Y=hhhh  "  raw 16-bit values in hex (1 g = 0x1000 at +-8 g)
//            line 2 "Z=hhhh  ID=hh ss"  ss = OK / ?? (other ID) / NG (no data)
//          SCL/SDA are open-drain: only 0 or Z is ever driven.
// Clock  : sysclk_i 125 MHz
// Reset  : btn_i[0], synchronized, active high at the pin
// -----------------------------------------------------------------------------
module gy521_test_top #(
    parameter [6:0]  I2C_ADDR  = 7'h68,       // AD0 open / low
    parameter        QTR_CYC   = 313,         // 1/4 SCL period: 99.8 kHz
    parameter        PWR_CYC   = 12_500_000,  // 100 ms power-on wait
    parameter        RETRY_CYC = 12_500_000,  // 100 ms wait after a failure
    parameter [1:0]  ACCEL_FS  = 2'd2,        // +-8 g, 4096 LSB/g
    parameter        SAMPLE_CYC = 1_250_000,  // 100 Hz sample rate
    parameter        SEC_CYC   = 125_000_000, // 1 s
    parameter        LCD_PWR   = 12_500_000,  // LCD: 100 ms power-on wait
    parameter        LCD_INIT  = 625_000,     // LCD: 5 ms after init steps
    parameter        LCD_WAIT  = 250_000,     // LCD: 2 ms after each byte
    parameter        LCD_PHASE = 1250,        // LCD: 10 us E phases
    parameter        BLINK_BIT = 25           // LD5 blink: 2^25 cycles half
) (
    input  wire       sysclk_i,
    input  wire [3:0] btn_i,
    input  wire [1:0] sw_i,
    output wire [3:0] led_o,
    output wire       led4_r_o,
    output wire       led4_g_o,
    output wire       led4_b_o,
    output wire       led5_r_o,
    output wire       led5_g_o,
    output wire       led5_b_o,
    inout  wire       gy_scl_io,        // P15, header SCL
    inout  wire       gy_sda_io,        // P16, header SDA
    output wire       lcd_rs_o,
    output wire       lcd_e_o,
    output wire [3:0] lcd_d_o
);
    // ---------------- input synchronizers ----------------
    reg [1:0] btn0_ff = 2'b00;
    reg [1:0] sw0_ff  = 2'b00;
    reg [1:0] sw1_ff  = 2'b00;
    always @(posedge sysclk_i) begin
        btn0_ff <= {btn0_ff[0], btn_i[0]};
        sw0_ff  <= {sw0_ff[0],  sw_i[0]};
        sw1_ff  <= {sw1_ff[0],  sw_i[1]};
    end
    wire rst_n   = ~btn0_ff[1];
    wire view    = sw0_ff[1];
    wire hold    = sw1_ff[1];

    // ---------------- 1 s heartbeat, blink counter ----------------
    reg [27:0] sec_cnt = 28'd0;
    reg        hb      = 1'b0;
    always @(posedge sysclk_i) begin
        if (!rst_n) begin
            sec_cnt <= 28'd0;
            hb      <= 1'b0;
        end else if (sec_cnt == SEC_CYC - 1) begin
            sec_cnt <= 28'd0;
            hb      <= ~hb;
        end else begin
            sec_cnt <= sec_cnt + 28'd1;
        end
    end

    reg [BLINK_BIT:0] blink_cnt = 0;
    always @(posedge sysclk_i) blink_cnt <= blink_cnt + 1'b1;
    wire blink = blink_cnt[BLINK_BIT];

    // ---------------- accelerometer reader ----------------
    wire               scl_low;
    wire               sda_low;
    wire signed [15:0] r_ax;
    wire signed [15:0] r_ay;
    wire signed [15:0] r_az;
    wire               smp;
    wire               valid;
    wire [7:0]         who;
    wire               who_seen;
    wire               nack_flag;
    wire               stuck;

    gy521_accel_reader #(
        .I2C_ADDR   (I2C_ADDR),
        .ACCEL_FS   (ACCEL_FS),
        .QTR_CYC    (QTR_CYC),
        .PWR_CYC    (PWR_CYC),
        .RETRY_CYC  (RETRY_CYC),
        .SAMPLE_CYC (SAMPLE_CYC)
    ) u_rd (
        .clk_i          (sysclk_i),
        .rst_n_i        (rst_n),
        .scl_i          (gy_scl_io),
        .sda_i          (gy_sda_io),
        .scl_low_o      (scl_low),
        .sda_low_o      (sda_low),
        .ax_o           (r_ax),
        .ay_o           (r_ay),
        .az_o           (r_az),
        .sample_valid_o (smp),
        .valid_o        (valid),
        .who_o          (who),
        .who_seen_o     (who_seen),
        .nack_o         (nack_flag),
        .stuck_o        (stuck)
    );

    // open-drain: drive 0 or release (Z); the pull-ups make the high level
    assign gy_scl_io = scl_low ? 1'b0 : 1'bz;
    assign gy_sda_io = sda_low ? 1'b0 : 1'bz;

    // shown values (frozen while sw_i[1] = 1), sample counter
    reg [15:0] ax     = 16'd0;
    reg [15:0] ay     = 16'd0;
    reg [15:0] az     = 16'd0;
    reg [4:0]  rd_cnt = 5'd0;
    reg        stream = 1'b0;
    always @(posedge sysclk_i) begin
        if (!rst_n) begin
            ax     <= 16'd0;
            ay     <= 16'd0;
            az     <= 16'd0;
            rd_cnt <= 5'd0;
            stream <= 1'b0;
        end else if (smp) begin
            if (!hold) begin
                ax <= r_ax;
                ay <= r_ay;
                az <= r_az;
            end
            rd_cnt <= rd_cnt + 5'd1;
            if (rd_cnt == 5'd31) stream <= ~stream;
        end
    end

    // ---------------- tilt and dominant axis ----------------
    wire signed [15:0] sx  = ax;
    wire signed [15:0] sy  = ay;
    // 0.375 g (about 22 degrees) in the selected range
    localparam [15:0]  TILT_TH = 16'h1800 >> ACCEL_FS;
    wire signed [15:0] th  = TILT_TH;
    wire signed [15:0] nth = -TILT_TH;

    wire [16:0] abs_x = ax[15] ? (17'd0 - {ax[15], ax}) : {1'b0, ax};
    wire [16:0] abs_y = ay[15] ? (17'd0 - {ay[15], ay}) : {1'b0, ay};
    wire [16:0] abs_z = az[15] ? (17'd0 - {az[15], az}) : {1'b0, az};

    wire dom_x = (abs_x >= abs_y) && (abs_x >= abs_z);
    wire dom_y = !dom_x && (abs_y >= abs_z);
    wire dom_z = !dom_x && !dom_y;
    wire dom_neg = dom_x ? ax[15] : (dom_y ? ay[15] : az[15]);

    wire [3:0] tilt_led = valid ? {sy < nth, sy > th, sx < nth, sx > th}
                                : 4'b0000;
    wire       who_ok   = who_seen && (who == 8'h68);
    wire [3:0] stat_led = {stream, nack_flag | stuck, hb, who_ok};

    assign led_o = view ? stat_led : tilt_led;

    // RGB LEDs at 1/8 duty (full brightness is glaring)
    reg [2:0] dim = 3'd0;
    always @(posedge sysclk_i) dim <= dim + 3'd1;
    wire on = (dim == 3'd0);

    // LD4 status colour
    wire st_blue   = stuck;
    wire st_red    = !stuck && nack_flag;
    wire st_green  = !stuck && !nack_flag && valid && who_ok;
    wire st_yellow = !stuck && !nack_flag && valid && !who_ok;
    assign led4_r_o = on & (st_red | st_yellow);
    assign led4_g_o = on & (st_green | st_yellow);
    assign led4_b_o = on & st_blue;

    // LD5 dominant axis, blinking when negative
    wire ax_on = on & valid & (~dom_neg | blink);
    assign led5_r_o = ax_on & dom_x;
    assign led5_g_o = ax_on & dom_y;
    assign led5_b_o = ax_on & dom_z;

    // ---------------- optional 1602A LCD ----------------
    function [7:0] hexc;
        input [3:0] n;
        begin
            hexc = (n < 4'd10) ? {4'h3, n} : (8'h37 + {4'h0, n});
        end
    endfunction

    reg [15:0] l_ax  = 16'd0;
    reg [15:0] l_ay  = 16'd0;
    reg [15:0] l_az  = 16'd0;
    reg [7:0]  l_who = 8'h00;
    reg [15:0] l_st  = "NG";

    localparam [127:0] L0 = "X=0000  Y=0000  ";
    localparam [127:0] L1 = "Z=0000  ID=00   ";

    function [7:0] str_at;
        input [127:0] s;
        input [3:0]   col;
        begin
            str_at = s[8*(15-col) +: 8];
        end
    endfunction

    function [7:0] char_at;
        input       line;
        input [3:0] col;
        begin
            if (!line) begin
                case (col)
                    4'd2:    char_at = hexc(l_ax[15:12]);
                    4'd3:    char_at = hexc(l_ax[11:8]);
                    4'd4:    char_at = hexc(l_ax[7:4]);
                    4'd5:    char_at = hexc(l_ax[3:0]);
                    4'd10:   char_at = hexc(l_ay[15:12]);
                    4'd11:   char_at = hexc(l_ay[11:8]);
                    4'd12:   char_at = hexc(l_ay[7:4]);
                    4'd13:   char_at = hexc(l_ay[3:0]);
                    default: char_at = str_at(L0, col);
                endcase
            end else begin
                case (col)
                    4'd2:    char_at = hexc(l_az[15:12]);
                    4'd3:    char_at = hexc(l_az[11:8]);
                    4'd4:    char_at = hexc(l_az[7:4]);
                    4'd5:    char_at = hexc(l_az[3:0]);
                    4'd11:   char_at = hexc(l_who[7:4]);
                    4'd12:   char_at = hexc(l_who[3:0]);
                    4'd14:   char_at = l_st[15:8];
                    4'd15:   char_at = l_st[7:0];
                    default: char_at = str_at(L1, col);
                endcase
            end
        end
    endfunction

    // idx 0..3 : 4-bit entry nibbles 3,3,3,2
    // idx 4..7 : function set, display on, clear, entry mode
    // idx 8    : DDRAM 0x00, idx 9..24 line 1
    // idx 25   : DDRAM 0x40, idx 26..41 line 2, then back to idx 8
    localparam [5:0] LIDX_LAST    = 6'd41;
    localparam [5:0] LIDX_REFRESH = 6'd8;

    reg  [5:0] lidx = 6'd0;
    reg        l_rs;
    reg        l_nib;
    reg  [7:0] l_data;
    wire [5:0] i_l0 = lidx - 6'd9;
    wire [5:0] i_l1 = lidx - 6'd26;

    always @(*) begin
        l_rs   = 1'b0;
        l_nib  = 1'b0;
        l_data = 8'h00;
        if (lidx <= 6'd2) begin
            l_nib  = 1'b1;
            l_data = 8'h30;
        end else if (lidx == 6'd3) begin
            l_nib  = 1'b1;
            l_data = 8'h20;
        end else if (lidx == 6'd4) begin
            l_data = 8'h28;                    // 4-bit, 2 lines, 5x8 font
        end else if (lidx == 6'd5) begin
            l_data = 8'h0C;                    // display on, cursor off
        end else if (lidx == 6'd6) begin
            l_data = 8'h01;                    // clear display
        end else if (lidx == 6'd7) begin
            l_data = 8'h06;                    // entry mode: increment
        end else if (lidx == 6'd8) begin
            l_data = 8'h80;                    // DDRAM address 0x00
        end else if (lidx <= 6'd24) begin
            l_rs   = 1'b1;
            l_data = char_at(1'b0, i_l0[3:0]);
        end else if (lidx == 6'd25) begin
            l_data = 8'hC0;                    // DDRAM address 0x40
        end else begin
            l_rs   = 1'b1;
            l_data = char_at(1'b1, i_l1[3:0]);
        end
    end

    wire [23:0] l_wait = (lidx <= 6'd7) ? LCD_INIT : LCD_WAIT;

    localparam [1:0] L_PWR  = 2'd0,
                     L_SEND = 2'd1,
                     L_BUSY = 2'd2;

    reg [1:0]  lstate   = L_PWR;
    reg [23:0] lpwr_cnt = 24'd0;
    reg        lstart   = 1'b0;
    wire       ldrv_busy;
    wire       ldrv_done;

    always @(posedge sysclk_i) begin
        lstart <= 1'b0;
        if (!rst_n) begin
            lstate   <= L_PWR;
            lpwr_cnt <= 24'd0;
            lidx     <= 6'd0;
        end else begin
            case (lstate)
                L_PWR: begin
                    if (lpwr_cnt == LCD_PWR - 1) begin
                        lstate <= L_SEND;
                    end else begin
                        lpwr_cnt <= lpwr_cnt + 24'd1;
                    end
                end
                L_SEND: begin
                    // snapshot the values once per screen refresh
                    if (lidx == LIDX_REFRESH) begin
                        l_ax  <= ax;
                        l_ay  <= ay;
                        l_az  <= az;
                        l_who <= who;
                        l_st  <= !valid ? "NG" : (who_ok ? "OK" : "??");
                    end
                    lstart <= 1'b1;
                    lstate <= L_BUSY;
                end
                L_BUSY: begin
                    if (ldrv_done) begin
                        lidx   <= (lidx == LIDX_LAST) ? LIDX_REFRESH
                                                      : lidx + 6'd1;
                        lstate <= L_SEND;
                    end
                end
                default: lstate <= L_PWR;
            endcase
        end
    end

    lcd1602_driver #(.PHASE_CYC(LCD_PHASE)) u_lcd (
        .clk_i      (sysclk_i),
        .rst_n_i    (rst_n),
        .start_i    (lstart),
        .rs_i       (l_rs),
        .data_i     (l_data),
        .nib_only_i (l_nib),
        .wait_cyc_i (l_wait),
        .busy_o     (ldrv_busy),
        .done_o     (ldrv_done),
        .lcd_rs_o   (lcd_rs_o),
        .lcd_e_o    (lcd_e_o),
        .lcd_d_o    (lcd_d_o)
    );
endmodule
