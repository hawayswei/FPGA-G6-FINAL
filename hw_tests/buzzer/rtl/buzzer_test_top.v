// -----------------------------------------------------------------------------
// Module : buzzer_test_top
// Owner  : integrator (hardware compatibility test, not part of guardian_top)
// Purpose: Stand-alone test of a buzzer module (pins GND VCC NC SIG) on a
//          PYNQ-Z2. SIG is driven from Arduino header AR4.
//          Works with both buzzer types:
//            active  buzzer: beeps while SIG is high (sw_i[1] = 0)
//            passive buzzer: needs a square wave on SIG (sw_i[1] = 1)
//          - btn_i[1] : short beep
//          - btn_i[2] : alarm pattern, ALARM_PULSES on/off pulses
//                       (same idea as the fall alarm)
//          - btn_i[3] : tone sweep, 4 square-wave tones (always a square
//                       wave, so it sounds on both buzzer types)
//          - btn_i[0] : reset (stops any sound)
//          - sw_i[0]  : 1 = sound enabled, 0 = mute. After programming the
//                       output stays muted until sw_i[0] has been seen at 0
//                       once, so a switch left up never beeps by surprise.
//          - sw_i[1]  : drive style of btn1/btn2: 0 = steady high (active),
//                       1 = PASSIVE_HALF square wave (passive)
//          - led_o[0] = SIG output, logical level (1 = sound on), so it
//                       mirrors the buzzer pin when SIG_ACTIVE_LOW = 0
//          - led_o[1] = pattern before the mute gate (shows the pattern
//                       even while muted)
//          - led_o[2] = sw_i[1] passive drive selected
//          - led_o[3] = sound enabled (armed and sw_i[0] = 1)
// Clock  : sysclk_i 125 MHz
// Reset  : btn_i[0], synchronized, active high at the pin
// -----------------------------------------------------------------------------
module buzzer_test_top #(
    parameter BEEP_CYC      = 18_750_000,  // 150 ms short beep
    parameter ALARM_ON_CYC  = 31_250_000,  // 250 ms alarm pulse on
    parameter ALARM_OFF_CYC = 31_250_000,  // 250 ms alarm pulse off
    parameter ALARM_PULSES  = 8,           // 8 pulses = 4 s
    parameter TONE_CYC      = 62_500_000,  // 500 ms per tone
    parameter PASSIVE_HALF  = 31_250,      // 2 kHz square for btn1/btn2
    parameter TONE0_HALF    = 125_000,     // 500 Hz
    parameter TONE1_HALF    = 62_500,      // 1 kHz
    parameter TONE2_HALF    = 31_250,      // 2 kHz
    parameter TONE3_HALF    = 15_625,      // 4 kHz
    // 1 for "low-level trigger" modules (PNP transistor, beep when SIG = 0).
    // Decide from the module photos; idle level is then 1 instead of 0.
    parameter SIG_ACTIVE_LOW = 0
) (
    input  wire       sysclk_i,
    input  wire [3:0] btn_i,
    input  wire [1:0] sw_i,
    output wire [3:0] led_o,
    output wire       buzzer_sig_o
);
    // ---------------- input synchronizers ----------------
    reg [7:0] in_ff = 8'd0;                // {stage2, stage1} x {btn[3:0]}
    // sw0 synchronizer starts at 1 ("switch up"): starting at 0 would look
    // like sw0 was low for two clocks and arm the output at power-up.
    reg [1:0] sw_ff0 = 2'b01;
    reg [1:0] sw_ff1 = 2'b01;
    reg [3:1] btn_prev = 3'b000;
    always @(posedge sysclk_i) begin
        in_ff    <= {in_ff[3:0], btn_i};
        sw_ff0   <= sw_i;
        sw_ff1   <= sw_ff0;
        btn_prev <= in_ff[7:5];
    end
    wire [3:0] btn_s   = in_ff[7:4];
    wire       rst_n   = ~btn_s[0];
    wire [3:1] btn_rise = btn_s[3:1] & ~btn_prev;
    wire       sw_on   = sw_ff1[0];
    wire       passive = sw_ff1[1];

    // ---------------- mute / arm ----------------
    reg armed = 1'b0;                      // set once sw0 has been seen low
    always @(posedge sysclk_i) begin
        if (!sw_on) armed <= 1'b1;
    end
    wire enabled = armed & sw_on;

    // ---------------- pattern sequencer ----------------
    localparam MD_IDLE  = 2'd0,
               MD_BEEP  = 2'd1,
               MD_ALARM = 2'd2,
               MD_TONES = 2'd3;

    reg [1:0]  mode    = MD_IDLE;
    reg [4:0]  seg     = 5'd0;             // segment index inside a pattern
    reg [27:0] seg_cnt = 28'd0;
    reg        restart = 1'b0;             // one-clock pulse, resets square

    // length of the current segment
    reg [27:0] seg_len;
    always @(*) begin
        case (mode)
            MD_BEEP:  seg_len = BEEP_CYC;
            MD_ALARM: seg_len = seg[0] ? ALARM_OFF_CYC : ALARM_ON_CYC;
            MD_TONES: seg_len = TONE_CYC;
            default:  seg_len = 28'd1;
        endcase
    end
    wire [4:0] seg_last = (mode == MD_ALARM) ? (2 * ALARM_PULSES - 1) :
                          (mode == MD_TONES) ? 5'd3 : 5'd0;

    always @(posedge sysclk_i) begin
        restart <= 1'b0;
        if (!rst_n) begin
            mode    <= MD_IDLE;
            seg     <= 5'd0;
            seg_cnt <= 28'd0;
        end else if (btn_rise != 3'b000) begin
            // newest button wins; btn3 > btn2 > btn1 if pressed together
            mode    <= btn_rise[3] ? MD_TONES :
                       btn_rise[2] ? MD_ALARM : MD_BEEP;
            seg     <= 5'd0;
            seg_cnt <= 28'd0;
            restart <= 1'b1;
        end else if (mode != MD_IDLE) begin
            if (seg_cnt == seg_len - 1) begin
                seg_cnt <= 28'd0;
                restart <= 1'b1;
                if (seg == seg_last) begin
                    mode <= MD_IDLE;
                    seg  <= 5'd0;
                end else begin
                    seg <= seg + 5'd1;
                end
            end else begin
                seg_cnt <= seg_cnt + 28'd1;
            end
        end
    end

    // gate: is the current segment a sounding segment?
    wire gate = (mode == MD_BEEP) ||
                (mode == MD_TONES) ||
                (mode == MD_ALARM && !seg[0]);

    // half period of the square wave, 0 = steady high
    reg [17:0] half;
    always @(*) begin
        if (mode == MD_TONES) begin
            case (seg[1:0])
                2'd0:    half = TONE0_HALF;
                2'd1:    half = TONE1_HALF;
                2'd2:    half = TONE2_HALF;
                default: half = TONE3_HALF;
            endcase
        end else begin
            half = passive ? PASSIVE_HALF : 18'd0;
        end
    end

    // ---------------- square-wave generator ----------------
    // half is registered (one clock late, inaudible) to cut the timing path
    reg [17:0] half_r = 18'd0;
    reg [17:0] sq_cnt = 18'd0;
    reg        sq     = 1'b1;              // starts high at each segment
    always @(posedge sysclk_i) begin
        half_r <= half;
        if (!rst_n || restart || half_r == 18'd0) begin
            sq_cnt <= 18'd0;
            sq     <= 1'b1;
        end else if (sq_cnt == half_r - 1) begin
            sq_cnt <= 18'd0;
            sq     <= ~sq;
        end else begin
            sq_cnt <= sq_cnt + 18'd1;
        end
    end

    // ---------------- output (registered, glitch free) ----------------
    reg pat = 1'b0;
    reg sig = 1'b0;                        // logical: 1 = sound on
    always @(posedge sysclk_i) begin
        pat <= gate & sq & rst_n;
        sig <= gate & sq & rst_n & enabled;
    end

    // led_o[0] shows the logical "sound on" level, independent of polarity
    assign buzzer_sig_o = SIG_ACTIVE_LOW ? ~sig : sig;
    assign led_o        = {enabled, passive, pat, sig};
endmodule
