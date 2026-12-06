// -----------------------------------------------------------------------------
// Module : lcd_status_screen
// Owner  : integrator
// Purpose: 1602A LCD (4-bit, write-only) screen of the Invisible Guardian.
//          Screens (16 x 2 characters), chosen from the system FSM state:
//            normal  : "X+0.51 Y-0.03   "      acceleration in g (1 g = 256);
//                                              ends in " MU" while the buzzer is muted;
//                                              "NO GY521" without sensor
//                      "Z-0.94 A   33.5C"      mode A/E/S and body temperature:
//                                              "HI38.5C" (zone >= 3), "LO29.0C"
//                                              (zone 0) or "NO TMP3" without sensor
//            set_show_i = 1 (normal state only), line 1 becomes
//                      "SET A 175cm     "      mode and height just chosen
//            ASK     : "ARE YOU OK?  09s"      seconds left to press BTN0
//                      "PK3.21g TH3.00g "      peak |a| of the fall and the
//                                              impact threshold in use
//            ALARM   : "ALARM: FALL!    " + the PK/TH line, or
//                      "ALARM: SOS!     " / "PRESS BTN0=CLEAR"
//          State, countdown, peak and mode are captured once per screen
//          refresh (about 14 per second); X/Y/Z only every XYZ_DIV-th refresh
//          so the last digit does not flicker with sensor noise.
//          The 4-bit sync sequence 3,3,3,2, function set and clear are sent
//          only after power-up and after a resync_i pulse (BTN2): the sync
//          nibbles switch the LCD through 8-bit mode and, with D3..D0
//          unwired, briefly to 1-line mode, which made the screen flicker
//          when it was repeated on every refresh (2026-12-02 version).
//          Values >= 10 g are shown as 9.99.
// Clock  : clk_i 125 MHz
// Reset  : rst_n_i synchronous, active low
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module lcd_status_screen #(
    parameter LCD_PWR   = 12_500_000,     // 100 ms power-on wait
    parameter LCD_INIT  = 625_000,        // 5 ms after the init / sync steps
    parameter LCD_WAIT  = 250_000,        // 2 ms after each other byte
    parameter LCD_PHASE = 1250,           // 10 us E phases
    parameter XYZ_DIV   = 4               // X/Y/Z update every 4th refresh
) (
    input  wire               clk_i,
    input  wire               rst_n_i,
    input  wire signed [15:0] accel_x_i,  // 256 LSB/g
    input  wire signed [15:0] accel_y_i,
    input  wire signed [15:0] accel_z_i,
    input  wire               accel_ok_i,
    input  wire [1:0]         sys_state_i, // 0 normal, 1 ASK, 2 ALARM
    input  wire [7:0]         ask_left_i,  // seconds
    input  wire               alarm_sos_i, // in ALARM: 1 = manual SOS
    input  wire [11:0]        peak_i,      // |a| of the last fall, LSB
    input  wire [11:0]        thr_i,       // impact threshold, LSB
    input  wire [1:0]         mode_i,      // 0 adult, 1 elderly, 2 sport
    input  wire [7:0]         height_i,    // cm
    input  wire               mute_i,      // buzzer muted (shown as "MU")
    input  wire               resync_i,    // one-clock pulse: full re-init + clear
    input  wire signed [8:0]  temp_x2_i,   // temperature, 0.5 C units
    input  wire               temp_ok_i,   // TMP3 answers
    input  wire [2:0]         temp_zone_i, // tmp_zone: 0 low, 1-2 normal, 3-4 high
    input  wire               set_show_i,  // 1 = show "SET <mode> <height>cm" on line 1
    output wire               lcd_rs_o,
    output wire               lcd_e_o,
    output wire [3:0]         lcd_d_o
);
    // ---------------- number formatting ----------------
    // Two register stages after the snapshot keep the arithmetic out of the
    // driver path (one combinational stage missed the 8 ns clock):
    //   stage 1: value -> {negative, integer digit, fraction 0..99}
    //   stage 2: digits -> the two 16-character lines
    // The snapshot changes once per refresh and the first character is sent
    // thousands of clocks later, so the extra latency is invisible.
    function [7:0] dig;                    // 0..9 -> ASCII
        input [3:0] n;
        dig = 8'h30 + {4'h0, n};
    endfunction

    // signed LSB value (256 per g) -> {neg, int 0..9, frac 0..99}, |v| <= 9.99 g
    function [11:0] fmt;
        input signed [15:0] v;
        reg   [15:0] a;
        reg   [15:0] c;
        reg   [15:0] f;
        begin
            a   = (v < 0) ? -v : v;
            c   = (a > 16'd2559) ? 16'd2559 : a;
            f   = ({8'd0, c[7:0]} * 16'd100) >> 8;
            fmt = {(v < 0), c[11:8], f[6:0]};
        end
    endfunction

    // "d.dd" from a stage-1 value
    function [31:0] g4;
        input [11:0] q;
        begin
            g4 = {dig(q[10:7]), ".", dig(q[6:0] / 10), dig(q[6:0] % 10)};
        end
    endfunction

    // "+d.dd" / "-d.dd"
    function [39:0] g5;
        input [11:0] q;
        begin
            g5 = {q[11] ? "-" : "+", g4(q)};
        end
    endfunction

    // ---------------- snapshot (once per refresh) ----------------
    reg signed [15:0] s_x = 16'sd0, s_y = 16'sd0, s_z = 16'sd0;
    reg        s_ok    = 1'b0;
    reg [1:0]  s_state = 2'd0;
    reg [7:0]  s_left  = 8'd0;
    reg        s_sos   = 1'b0;
    reg [11:0] s_peak  = 12'd0, s_thr = 12'd0;
    reg [1:0]  s_mode  = 2'd0;
    reg [7:0]  s_h     = 8'd0;
    reg        s_mute  = 1'b0;
    reg signed [8:0] s_t = 9'sd0;
    reg        s_tok   = 1'b0;
    reg [2:0]  s_tz    = 3'd2;
    reg        s_set   = 1'b0;

    // ---------------- stage 1 ----------------
    reg [11:0] q_x = 12'd0, q_y = 12'd0, q_z = 12'd0, q_pk = 12'd0, q_th = 12'd0;
    reg [3:0]  q_lt = 4'd0, q_lo = 4'd0;              // seconds left, 2 digits
    reg [3:0]  q_hh = 4'd0, q_ht = 4'd0, q_ho = 4'd0;  // height, 3 digits
    reg [3:0]  q_tt = 4'd0, q_to = 4'd0;              // temperature, 2 digits
    reg        q_tf = 1'b0;                           // .5
    wire [7:0] t_int  = (s_t < 0) ? 8'd0 : (s_t > 9'sd199) ? 8'd99 : {1'b0, s_t[7:1]};
    wire [7:0] t_ten  = t_int / 10;
    wire [7:0] t_one  = t_int % 10;
    wire [7:0] left_c = (s_left > 8'd99) ? 8'd99 : s_left;
    wire [7:0] h_hun  = s_h / 100;
    wire [7:0] h_ten  = (s_h / 10) % 10;
    wire [7:0] h_one  = s_h % 10;
    wire [7:0] l_ten  = left_c / 10;
    wire [7:0] l_one  = left_c % 10;

    always @(posedge clk_i) begin
        q_x  <= fmt(s_x);
        q_y  <= fmt(s_y);
        q_z  <= fmt(s_z);
        q_pk <= fmt({4'd0, s_peak});
        q_th <= fmt({4'd0, s_thr});
        q_lt <= l_ten[3:0];
        q_lo <= l_one[3:0];
        q_hh <= h_hun[3:0];
        q_ht <= h_ten[3:0];
        q_ho <= h_one[3:0];
        q_tt <= t_ten[3:0];
        q_to <= t_one[3:0];
        q_tf <= (s_t > 9'sd0 && s_t <= 9'sd199) ? s_t[0] : 1'b0;
    end

    // ---------------- stage 2: the two lines ----------------
    wire [7:0]   mode_c  = (s_mode == 2'd1) ? "E" : (s_mode == 2'd2) ? "S" : "A";
    wire [127:0] pk_line = {"PK", g4(q_pk), "g TH", g4(q_th), "g "};
    // 7 characters: "  33.5C", "HI38.5C", "LO29.0C" or "NO TMP3"
    wire [15:0]  t_tag   = (s_tz >= 3'd3) ? "HI" : (s_tz == 3'd0) ? "LO" : "  ";
    wire [55:0]  t_field = s_tok ? {t_tag, dig(q_tt), dig(q_to), ".", q_tf ? "5" : "0", "C"}
                                 : "NO TMP3";

    reg [127:0] line0 = {16{8'h20}}, line1 = {16{8'h20}};
    always @(posedge clk_i) begin
        case (s_state)
            2'd1: begin
                line0 <= {"ARE YOU OK?  ", dig(q_lt), dig(q_lo), "s"};
                line1 <= pk_line;
            end
            2'd2: begin
                if (s_sos) begin
                    line0 <= "ALARM: SOS!     ";
                    line1 <= "PRESS BTN0=CLEAR";
                end else begin
                    line0 <= "ALARM: FALL!    ";
                    line1 <= pk_line;
                end
            end
            default: begin
                if (s_set)
                    line0 <= {"SET ", mode_c, " ", dig(q_hh), dig(q_ht), dig(q_ho), "cm     "};
                else if (s_ok)
                    line0 <= {"X", g5(q_x), " Y", g5(q_y), s_mute ? " MU" : "   "};
                else
                    line0 <= {"NO GY521     ", s_mute ? " MU" : "   "};
                line1 <= {"Z", g5(q_z), " ", mode_c, " ", t_field};
            end
        endcase
    end

    // ---------------- byte sequence ----------------
    // idx 0..3 : 4-bit sync nibbles 3,3,3,2       (power-up / resync only)
    // idx 4..7 : function set, display on, clear, entry mode
    // idx 8    : DDRAM 0x00, idx 9..24 line 1
    // idx 25   : DDRAM 0x40, idx 26..41 line 2, then back to idx 8
    //            (or idx 0 when a resync was requested)
    localparam [5:0] LIDX_LAST = 6'd41;

    reg  [5:0] lidx    = 6'd0;
    reg        sync_req = 1'b0;
    reg [2:0]  xyz_cnt  = 3'd0;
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
            l_data = line0[8 * (15 - i_l0[3:0]) +: 8];
        end else if (lidx == 6'd25) begin
            l_data = 8'hC0;                    // DDRAM address 0x40
        end else begin
            l_rs   = 1'b1;
            l_data = line1[8 * (15 - i_l1[3:0]) +: 8];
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

    always @(posedge clk_i) begin
        lstart <= 1'b0;
        if (!rst_n_i) begin
            lstate   <= L_PWR;
            lpwr_cnt <= 24'd0;
            lidx     <= 6'd0;
            sync_req <= 1'b0;
            xyz_cnt  <= 3'd0;
        end else begin
            if (resync_i) sync_req <= 1'b1;
            case (lstate)
                L_PWR: begin
                    if (lpwr_cnt == LCD_PWR - 1) lstate <= L_SEND;
                    else                         lpwr_cnt <= lpwr_cnt + 24'd1;
                end
                L_SEND: begin
                    if (lidx == 6'd8) begin
                        if (xyz_cnt == 3'd0) begin
                            s_x <= accel_x_i;
                            s_y <= accel_y_i;
                            s_z <= accel_z_i;
                        end
                        xyz_cnt <= (xyz_cnt >= XYZ_DIV - 1) ? 3'd0 : xyz_cnt + 3'd1;
                        s_ok    <= accel_ok_i;
                        s_state <= sys_state_i;
                        s_left  <= ask_left_i;
                        s_sos   <= alarm_sos_i;
                        s_peak  <= peak_i;
                        s_thr   <= thr_i;
                        s_mode  <= mode_i;
                        s_h     <= height_i;
                        s_mute  <= mute_i;
                        s_t     <= temp_x2_i;
                        s_tok   <= temp_ok_i;
                        s_tz    <= temp_zone_i;
                        s_set   <= set_show_i;
                    end
                    lstart <= 1'b1;
                    lstate <= L_BUSY;
                end
                L_BUSY: begin
                    if (ldrv_done) begin
                        if (lidx != LIDX_LAST) begin
                            lidx <= lidx + 6'd1;
                        end else if (sync_req && !resync_i) begin
                            lidx     <= 6'd0;          // full re-init + clear
                            sync_req <= 1'b0;
                        end else begin
                            lidx <= 6'd8;              // rewrite the two lines
                        end
                        lstate <= L_SEND;
                    end
                end
                default: lstate <= L_PWR;
            endcase
        end
    end

    lcd_1602_driver #(.PHASE_CYC(LCD_PHASE)) u_lcd (
        .clk_i      (clk_i),
        .rst_n_i    (rst_n_i),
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
