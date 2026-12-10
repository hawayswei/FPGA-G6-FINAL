// ============================================================================
// Module : guardian_top
// Owner  : integrator (only the integrator edits this file)
// Purpose: Top level of the Invisible Guardian (fall detection) project.
//          accelerometer (or test source) -> fall detector -> system FSM
//          -> LEDs and Bluetooth messages; Bluetooth commands set the user
//          mode and height; TMP3 temperature -> RGB LED and Bluetooth events.
//          An ILA records the acceleration stream for the fall experiments.
// Sensor : GY-521 (MPU-6050, I2C 0x68) on the Arduino header SCL/SDA pins
//          (P15/P16), replacing the Pmod ACL2 since 2026-11-30. Values are
//          scaled to 256 LSB/g in acl_gy521 (old ADXL362 scale: ~250 LSB/g).
// Clock  : sysclk_i = 125 MHz (PYNQ-Z2 pin H16). All logic uses this clock.
// Reset  : synchronous, active-low rst_n: after configuration and while
//          btn_i[3] is held longer than RESET_HOLD_CYC (3 s).
//
// Controls
//   btn_i[0] : user button. ASK: short press = I am OK (cancel).
//              ALARM: short press = clear. Any time: hold 2 s = manual SOS.
//   btn_i[1] : short press = buzzer mute on/off (LCD shows "MU" while muted)
//   btn_i[2] : short press = adult mode (normal thresholds, LCD "A");
//              hold 2 s = LCD full re-init and clear (garbage after a loose wire)
//   btn_i[3] : short press = elderly mode (sensitive thresholds, LCD "E");
//              hold 3 s = reset
//   Bluetooth: A/E/S set the mode as well (the last mode command, button or
//   Bluetooth, wins); Hnnn sets the height (100..220 cm) without touching
//   the mode. After any setting the LCD shows "SET A 175cm" for 3 s.
//   sw_i[0]  : 1 = use the built-in test data instead of the sensor
//   sw_i[1]  : 1 = EASY TEST thresholds (free fall < 0.8 g for 30 ms, impact
//              > 1.8 g within 1 s) to try the LCD / buzzer / Bluetooth by
//              hand; 0 = normal LUT thresholds. The posture check is off
//              (was sw_i[1] before 2026-12-06).
// Indicators
//   led_o[0] : heartbeat, about 1 Hz
//   led_o[1] : acceleration source OK (GY-521 answers and data is live, or
//              test data selected)
//   led_o[2] : blinks while asking "Are you OK?"
//   led_o[3] : ALARM
//   LD4 (RGB): temperature zone color (off when the TMP3 does not answer)
//   LD5 blue : fall detector is busy (free fall seen, checking impact/stillness)
//   LD5 red  : buzzer SIG output (lit = FPGA drives the buzzer, after mute)
//   LCD 1602 : normal = X/Y/Z in g + mode/height; ASK = "ARE YOU OK?" with
//              countdown, peak |a| and impact threshold; ALARM = FALL / SOS
//   Buzzer   : ASK = short beep every second, ALARM = 250 ms on/off
//
// Everything that is likely to be tuned (times, texts, colors) is a
// parameter of the sub-modules and is set in the "Tuning" section below or
// in rtl/fall/fall_thresh_lut.v (thresholds). See docs/TUNING.md.
// ============================================================================
`timescale 1ns / 1ps

module guardian_top (
    input  wire       sysclk_i,     // 125 MHz board clock
    input  wire [3:0] btn_i,        // push buttons, 1 = pressed
    input  wire [1:0] sw_i,         // slide switches
    output wire [3:0] led_o,        // user LEDs
    output wire       led4_r_o,     // RGB LED LD4
    output wire       led4_g_o,
    output wire       led4_b_o,
    output wire       led5_r_o,     // RGB LED LD5 red = buzzer SIG mirror
    output wire       led5_b_o,     // RGB LED LD5 blue = fall detector busy
    // GY-521 (MPU-6050) on the Arduino header I2C pins, open drain
    inout  wire       gy_scl_io,
    inout  wire       gy_sda_io,
    // Bluetooth module (UART) on Pmod A, bottom row
    output wire       bt_tx_o,      // FPGA -> module RXD
    input  wire       bt_rx_i,      // module TXD -> FPGA
    // Pmod TMP3 (I2C) on Pmod B
    output wire       tmp_scl_o,
    inout  wire       tmp_sda_io,
    // 1602A LCD (4-bit, write-only) on Arduino AR8..AR13
    output wire       lcd_rs_o,
    output wire       lcd_e_o,
    output wire [3:0] lcd_d_o,
    // Grove buzzer (active, high = sound) on Arduino AR4
    output wire       buzzer_sig_o
);

    // ---- Tuning ---------------------------------------------------------------
    localparam CLK_HZ          = 125000000;
    localparam ASK_SECONDS     = 10;           // time to answer "Are you OK?"
    localparam REPEAT_SECONDS  = 5;            // alert repeat period in ALARM
    localparam LONG_PRESS_CYC  = 2 * CLK_HZ;   // hold time for manual SOS
    localparam UART_CLKS_PER_BIT = 13021;      // 9600 baud
    localparam RESET_HOLD_CYC  = 3 * CLK_HZ;   // BTN3 hold time for reset

    // ---- Reset, heartbeat, switches -----------------------------------------
    wire rst_n;
    wire beat;
    reg  [1:0] sw_s1_r = 2'b00, sw_s2_r = 2'b00;
    reg  [24:0] blink_cnt_r = 25'd0;           // bit 24 toggles at about 3.7 Hz

    // BTN3 held for RESET_HOLD_CYC -> reset (a short press selects elderly
    // mode). This counter has no reset of its own on purpose.
    reg [1:0]  rst_btn_s_r  = 2'b00;
    reg [28:0] rst_hold_cnt = 29'd0;
    reg        rst_hold_r   = 1'b0;
    always @(posedge sysclk_i) begin
        rst_btn_s_r <= {rst_btn_s_r[0], btn_i[3]};
        if (!rst_btn_s_r[1]) begin
            rst_hold_cnt <= 29'd0;
            rst_hold_r   <= 1'b0;
        end else if (rst_hold_cnt == RESET_HOLD_CYC - 1) begin
            rst_hold_r   <= 1'b1;
        end else begin
            rst_hold_cnt <= rst_hold_cnt + 29'd1;
        end
    end

    ctrl_reset_sync u_reset_sync (
        .clk_i     (sysclk_i),
        .rst_btn_i (rst_hold_r),
        .rst_n_o   (rst_n)
    );

    ctrl_heartbeat #(.WIDTH(27)) u_heartbeat (
        .clk_i   (sysclk_i),
        .rst_n_i (rst_n),
        .beat_o  (beat)
    );

    always @(posedge sysclk_i) begin
        sw_s1_r     <= sw_i;
        sw_s2_r     <= sw_s1_r;
        blink_cnt_r <= blink_cnt_r + 25'd1;
    end
    wire use_test_data = sw_s2_r[0];
    wire easy_thr      = sw_s2_r[1];

    // ---- Acceleration source ------------------------------------------------
    wire signed [15:0] sen_x, sen_y, sen_z, tst_x, tst_y, tst_z;
    wire               sen_valid, sen_dev_ok, tst_valid;

    wire gy_scl_low, gy_sda_low;
    assign gy_scl_io = gy_scl_low ? 1'b0 : 1'bz;       // open drain
    assign gy_sda_io = gy_sda_low ? 1'b0 : 1'bz;

    acl_gy521 u_accel (
        .clk_i        (sysclk_i),
        .rst_n_i      (rst_n),
        .scl_i        (gy_scl_io),
        .sda_i        (gy_sda_io),
        .scl_low_o    (gy_scl_low),
        .sda_low_o    (gy_sda_low),
        .accel_x_o    (sen_x),
        .accel_y_o    (sen_y),
        .accel_z_o    (sen_z),
        .data_valid_o (sen_valid),
        .dev_ok_o     (sen_dev_ok),
        .who_o        ()
    );

    acl_test_source u_test_source (
        .clk_i        (sysclk_i),
        .rst_n_i      (rst_n),
        .accel_x_o    (tst_x),
        .accel_y_o    (tst_y),
        .accel_z_o    (tst_z),
        .data_valid_o (tst_valid)
    );

    reg signed [15:0] accel_x = 16'sd0, accel_y = 16'sd0, accel_z = 16'sd0;
    reg               accel_valid = 1'b0;
    always @(posedge sysclk_i) begin
        accel_x     <= use_test_data ? tst_x     : sen_x;
        accel_y     <= use_test_data ? tst_y     : sen_y;
        accel_z     <= use_test_data ? tst_z     : sen_z;
        accel_valid <= use_test_data ? tst_valid : sen_valid;
    end
    wire accel_ok = use_test_data | sen_dev_ok;

    // ---- Bluetooth: commands in ---------------------------------------------
    wire [7:0] bt_rx_data;
    wire       bt_rx_valid;
    wire [1:0] bt_mode;
    wire [7:0] user_height;
    wire       cfg_update;
    wire       bt_mode_set;                     // A / E / S received
    wire       cfg_query;                       // '?' received

    bt_uart_rx #(.CLKS_PER_BIT(UART_CLKS_PER_BIT)) u_bt_rx (
        .clk_i   (sysclk_i),
        .rst_n_i (rst_n),
        .rx_i    (bt_rx_i),
        .data_o  (bt_rx_data),
        .valid_o (bt_rx_valid)
    );

    bt_cmd_parser u_bt_parser (
        .clk_i        (sysclk_i),
        .rst_n_i      (rst_n),
        .rx_data_i    (bt_rx_data),
        .rx_valid_i   (bt_rx_valid),
        .mode_o       (bt_mode),
        .height_o     (user_height),
        .cfg_update_o (cfg_update),
        .mode_set_o   (bt_mode_set),
        .query_o      (cfg_query)
    );

    // ---- User mode: BTN2 = adult, BTN3 = elderly, or Bluetooth A/E/S ---------
    wire       mode_adult_btn, mode_elder_btn, lcd_resync;
    reg  [1:0] user_mode = 2'd0;

    ctrl_button #(.LONG_CYCLES(LONG_PRESS_CYC)) u_btn2 (
        .clk_i   (sysclk_i),
        .rst_n_i (rst_n),
        .btn_i   (btn_i[2]),
        .short_o (mode_adult_btn),
        .long_o  (lcd_resync),                  // hold 2 s: LCD re-init
        .held_o  ()
    );

    ctrl_button #(.LONG_CYCLES(LONG_PRESS_CYC)) u_btn3 (
        .clk_i   (sysclk_i),
        .rst_n_i (rst_n),
        .btn_i   (btn_i[3]),
        .short_o (mode_elder_btn),
        .long_o  (),                            // hold 3 s: reset (above)
        .held_o  ()
    );

    always @(posedge sysclk_i) begin
        if (!rst_n)              user_mode <= 2'd0;
        else if (mode_adult_btn) user_mode <= 2'd0;
        else if (mode_elder_btn) user_mode <= 2'd1;
        else if (bt_mode_set)    user_mode <= bt_mode;
    end

    // LCD "SET" screen for SET_SHOW_CYC after a mode or height change
    localparam SET_SHOW_CYC = 3 * CLK_HZ;
    reg [28:0] set_show_cnt = 29'd0;
    always @(posedge sysclk_i) begin
        if (!rst_n)
            set_show_cnt <= 29'd0;
        else if (cfg_update || mode_adult_btn || mode_elder_btn)
            set_show_cnt <= SET_SHOW_CYC;
        else if (set_show_cnt != 29'd0)
            set_show_cnt <= set_show_cnt - 29'd1;
    end
    wire set_show = (set_show_cnt != 29'd0);

    // ---- Fall detection -------------------------------------------------------
    wire [23:0] lft_sq, uft_sq, mag_sq;
    wire [7:0]  fall_window, fall_ff_min;
    wire [8:0]  lft_cg, uft_cg;                 // thresholds in 0.01 g (report only)
    wire [23:0] lut_lft_sq, lut_uft_sq;
    wire [7:0]  lut_window, lut_ff_min;
    wire [8:0]  lut_lft_cg, lut_uft_cg;

    // sw1 = easy test thresholds (hand tests of the alarm chain only)
    localparam [23:0] EASY_LFT_SQ = 24'd42025;   // (0.8 g * 256)^2 = 205^2
    localparam [23:0] EASY_UFT_SQ = 24'd212521;  // (1.8 g * 256)^2 = 461^2
    localparam [7:0]  EASY_FF_MIN = 8'd3;        // 30 ms
    localparam [7:0]  EASY_WINDOW = 8'd100;      // 1 s
    assign lft_sq      = easy_thr ? EASY_LFT_SQ : lut_lft_sq;
    assign uft_sq      = easy_thr ? EASY_UFT_SQ : lut_uft_sq;
    assign fall_ff_min = easy_thr ? EASY_FF_MIN : lut_ff_min;
    assign fall_window = easy_thr ? EASY_WINDOW : lut_window;
    assign lft_cg      = easy_thr ? 9'd80  : lut_lft_cg;
    assign uft_cg      = easy_thr ? 9'd180 : lut_uft_cg;
    wire        fall_pulse, mag_valid;
    wire [2:0]  fall_state;

    // Posture check (from recorded trials): after the impact the arm's gravity
    // direction must have turned >= 30 deg against every reference snapshot
    // 1.0 .. 2.5 s before the free fall (2026-12-10; was 25 deg against one
    // snapshot on 2026-12-09). This rejects hard sitting down, jumping and
    // reaching up, whose free fall + impact can look like a fall.
    // On in every mode (adult and elderly); off with SW1 (easy hand tests).
    localparam signed [31:0] POSTURE_DOT_30DEG = 32'sd56756;  // cos(30 deg) * 65536
    wire posture_en = ~easy_thr;

    fall_thresh_lut u_fall_lut (
        .clk_i    (sysclk_i),
        .rst_n_i  (rst_n),
        .mode_i   (user_mode),
        .height_i (user_height),
        .lft_sq_o (lut_lft_sq),
        .uft_sq_o (lut_uft_sq),
        .ff_min_o (lut_ff_min),
        .window_o (lut_window),
        .lft_cg_o (lut_lft_cg),
        .uft_cg_o (lut_uft_cg),
        .band_o   ()
    );

    fall_detect #(
        .POSTURE_DOT_MAX (POSTURE_DOT_30DEG)
    ) u_fall_detect (
        .clk_i          (sysclk_i),
        .rst_n_i        (rst_n),
        .sample_valid_i (accel_valid),
        .accel_x_i      (accel_x),
        .accel_y_i      (accel_y),
        .accel_z_i      (accel_z),
        .lft_sq_i       (lft_sq),
        .uft_sq_i       (uft_sq),
        .window_i       (fall_window),
        .ff_min_i       (fall_ff_min),
        .posture_en_i   (posture_en),
        .fall_o         (fall_pulse),
        .state_o        (fall_state),
        .mag_sq_o       (mag_sq),
        .mag_valid_o    (mag_valid)
    );

    // ---- User button and system FSM -----------------------------------------
    wire       btn_short, btn_long, btn_held;
    wire [1:0] sys_state;
    wire [7:0] ask_left;
    wire       alarm_sos, ev_ask, ev_fall, ev_sos, ev_ok;

    ctrl_button #(.LONG_CYCLES(LONG_PRESS_CYC)) u_button (
        .clk_i   (sysclk_i),
        .rst_n_i (rst_n),
        .btn_i   (btn_i[0]),
        .short_o (btn_short),
        .long_o  (btn_long),
        .held_o  (btn_held)
    );

    ctrl_guardian_fsm #(
        .CYCLES_PER_SECOND (CLK_HZ),
        .ASK_SECONDS       (ASK_SECONDS),
        .REPEAT_SECONDS    (REPEAT_SECONDS)
    ) u_fsm (
        .clk_i       (sysclk_i),
        .rst_n_i     (rst_n),
        .fall_i      (fall_pulse),
        .btn_short_i (btn_short),
        .btn_long_i  (btn_long),
        .state_o     (sys_state),
        .ask_left_o  (ask_left),
        .alarm_sos_o (alarm_sos),
        .ev_ask_o    (ev_ask),
        .ev_fall_o   (ev_fall),
        .ev_sos_o    (ev_sos),
        .ev_ok_o     (ev_ok)
    );

    // ---- Temperature ----------------------------------------------------------
    wire              tmp_sda_low;
    wire signed [8:0] temp_x2;
    wire              temp_valid, temp_update, ev_temp_high, ev_temp_low;
    wire [2:0]        temp_zone;

    assign tmp_sda_io = tmp_sda_low ? 1'b0 : 1'bz;     // open drain

    tmp_tmp3_reader u_tmp_reader (
        .clk_i     (sysclk_i),
        .rst_n_i   (rst_n),
        .scl_o     (tmp_scl_o),
        .sda_low_o (tmp_sda_low),
        .sda_i     (tmp_sda_io),
        .temp_x2_o (temp_x2),
        .valid_o   (temp_valid),
        .update_o  (temp_update)
    );

    tmp_zone u_tmp_zone (
        .clk_i         (sysclk_i),
        .rst_n_i       (rst_n),
        .temp_x2_i     (temp_x2),
        .temp_valid_i  (temp_valid),
        .temp_update_i (temp_update),
        .zone_o        (temp_zone),
        .ev_high_o     (ev_temp_high),
        .ev_low_o      (ev_temp_low),
        .rgb_r_o       (led4_r_o),
        .rgb_g_o       (led4_g_o),
        .rgb_b_o       (led4_b_o)
    );

    // ---- Bluetooth: messages out ---------------------------------------------
    // Two transmitters share bt_tx_o (both idle high, so they are ANDed):
    //   bt_msg_tx     : alerts and "SET"
    //   bt_cfg_report : answer to '?', starts only while bt_msg_tx is idle with
    //                   nothing pending, and holds bt_msg_tx while it sends.
    // Lines never mix and nothing is lost; an alert that comes while a report
    // is being sent waits for it (at most one line, about 35 ms).
    wire msg_tx, msg_busy, rep_tx, rep_busy;
    assign bt_tx_o = msg_tx & rep_tx;

    bt_cfg_report #(.CLKS_PER_BIT(UART_CLKS_PER_BIT)) u_bt_report (
        .clk_i       (sysclk_i),
        .rst_n_i     (rst_n),
        .query_i     (cfg_query),
        .line_busy_i (msg_busy),
        .mode_i      (user_mode),
        .height_i    (user_height),
        .lft_cg_i    (lft_cg),
        .uft_cg_i    (uft_cg),
        .ff_min_i    (fall_ff_min),
        .window_i    (fall_window),
        .tx_o        (rep_tx),
        .busy_o      (rep_busy)
    );

    // The texts can be changed here without touching any logic (max 16 chars).
    bt_msg_tx #(
        .CLKS_PER_BIT (UART_CLKS_PER_BIT),
        .MSG0 ("FALL"),
        .MSG1 ("SOS"),
        .MSG2 ("OK"),
        .MSG3 ("TEMP HIGH"),
        .MSG4 ("TEMP LOW"),
        .MSG5 ("SET"),
        .MSG6 ("ARE YOU OK?"),
        .MSG7 ("")
    ) u_bt_msg (
        .clk_i   (sysclk_i),
        .rst_n_i (rst_n),
        .req_i   ({1'b0, ev_ask, cfg_update, ev_temp_low, ev_temp_high, ev_ok, ev_sos, ev_fall}),
        .hold_i  (rep_busy),
        .tx_o    (msg_tx),
        .busy_o  (msg_busy)
    );

    // ---- LCD and buzzer ---------------------------------------------------------
    wire [11:0] peak_lsb, thr_lsb;
    wire        mute_short, buz_sound, buz_sig;
    reg         mute_r = 1'b0;

    ctrl_button #(.LONG_CYCLES(LONG_PRESS_CYC)) u_mute_button (
        .clk_i   (sysclk_i),
        .rst_n_i (rst_n),
        .btn_i   (btn_i[1]),
        .short_o (mute_short),
        .long_o  (),
        .held_o  ()
    );

    always @(posedge sysclk_i) begin
        if (!rst_n)          mute_r <= 1'b0;
        else if (mute_short) mute_r <= ~mute_r;
    end

    lcd_peak_meter u_peak (
        .clk_i       (sysclk_i),
        .rst_n_i     (rst_n),
        .mag_valid_i (mag_valid),
        .mag_sq_i    (mag_sq),
        .state_i     (fall_state),
        .uft_sq_i    (uft_sq),
        .fall_i      (fall_pulse),
        .peak_o      (peak_lsb),
        .thr_o       (thr_lsb)
    );

    lcd_status_screen u_lcd (
        .clk_i       (sysclk_i),
        .rst_n_i     (rst_n),
        .accel_x_i   (accel_x),
        .accel_y_i   (accel_y),
        .accel_z_i   (accel_z),
        .accel_ok_i  (accel_ok),
        .sys_state_i (sys_state),
        .ask_left_i  (ask_left),
        .alarm_sos_i (alarm_sos),
        .peak_i      (peak_lsb),
        .thr_i       (thr_lsb),
        .mode_i      (user_mode),
        .height_i    (user_height),
        .mute_i      (mute_r),
        .resync_i    (lcd_resync),
        .temp_x2_i   (temp_x2),
        .temp_ok_i   (temp_valid),
        .temp_zone_i (temp_zone),
        .set_show_i  (set_show),
        .lcd_rs_o    (lcd_rs_o),
        .lcd_e_o     (lcd_e_o),
        .lcd_d_o     (lcd_d_o)
    );

    buz_alarm u_buzzer (
        .clk_i       (sysclk_i),
        .rst_n_i     (rst_n),
        .sys_state_i (sys_state),
        .mute_i      (mute_r),
        .sig_o       (buz_sig),
        .sound_o     (buz_sound)
    );

    // ---- Indicators -------------------------------------------------------------
    assign led_o[0] = beat;
    assign led_o[1] = accel_ok;
    assign led_o[2] = (sys_state == 2'd1) & blink_cnt_r[24];
    assign led_o[3] = (sys_state == 2'd2);
    assign led5_b_o = (fall_state != 3'd0) & blink_cnt_r[12];   // dimmed
    // Same register drives the pin and the LED, so the LED shows exactly what
    // leaves the FPGA. If LD5 red blinks but the buzzer is silent, the
    // problem is after the pin (wire, AR4, common GND, module power).
    assign buzzer_sig_o = buz_sig;
    assign led5_r_o     = buz_sig;

    // ---- ILA: recording for the fall experiments (scripts/capture.tcl) --------
    // The ILA stores one point per sample (when accel_valid = 1), so the
    // one-cycle fall pulse is held until the next sample has been stored.
    reg fall_flag_r = 1'b0;
    always @(posedge sysclk_i) begin
        if (!rst_n)           fall_flag_r <= 1'b0;
        else if (fall_pulse)  fall_flag_r <= 1'b1;
        else if (accel_valid) fall_flag_r <= 1'b0;
    end

    ila_accel u_ila (
        .clk    (sysclk_i),
        .probe0 (accel_valid),
        .probe1 (accel_x),
        .probe2 (accel_y),
        .probe3 (accel_z),
        .probe4 (mag_sq),
        .probe5 (fall_state),
        .probe6 (sys_state),
        .probe7 (fall_flag_r)
    );

endmodule
