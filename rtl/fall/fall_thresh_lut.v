// ============================================================================
// Module : fall_thresh_lut
// Owner  : member-b (table), integrator (wiring). Replaces fall_param_lut
//          in guardian_top since 2026-12-02.
// Purpose: Personalized fall-detection parameters, 5 height bands x 3
//          sensitivity modes, taken from
//          docs/fall/ArmGuardian_Fall_Detection_LUT.xlsx (sheet 1).
//          mode and height come from the tablet over Bluetooth
//          (bt_cmd_parser: E / A / S and H165).
//
//          Mode encoding is the one of bt_cmd_parser (NOT the column order
//          of the spreadsheet):
//            2'b00 = adult   (medium sensitivity)
//            2'b01 = elderly (high sensitivity)
//            2'b10 = sport   (low sensitivity)
//            2'b11 = not used, treated as adult
//
//          Units: the spreadsheet gives thresholds in g for the GY-521 8-bit
//          format (>> 20). Here they are converted to the 24-bit squared
//          format fall_detect uses, with the GY-521 scale of acl_gy521:
//          1 g = 256 LSB (4096 LSB/g >>> 4), so
//            threshold = round(g * 256)^2      (half rounds up)
//          The *_cg_o outputs give the same thresholds in 0.01 g, only for
//          reporting to the tablet.
//
//          Height bands (cm): <150, 150-159, 160-169, 170-179, >=180.
//
//          2026-12-09: the ADULT free-fall threshold (0.70 g) and shortest
//          free fall (5 samples = 50 ms, all bands) were re-tuned from 23
//          recorded trials (data/trials/*_P_*, *_B_*; 150 and 185 cm), together
//          with the posture check enabled in guardian_top.
//          2026-12-10: the ADULT impact threshold was 1.80 g for every height
//          (was 2.65-3.15 g); see docs/fall/TUNING_LOG.md.
//          2026-12-13: adult and elderly rows replaced by the 2 x 5
//          height-interpolated table docs/fall/ArmGuardian_Fall_Detection_LUT_2x5_interp.xlsx
//          (anchors 150 / 167 / 185 cm). The window now depends on the mode
//          too. Elderly: LFT 0.75 g, shorter ff_min, lower UFT and longer
//          window than adult. Sport rows are the old estimates (not used).
//          When numbers change, update this file, the spreadsheet,
//          sim/fall/tb_fall_thresh_lut.v and tools/fall_model.py param_lut()
//          (bit-exact copy), then run tools/gen_fall_vectors.py.
// Clock  : clk_i (125 MHz system clock). Outputs are registered, one cycle
//          after mode_i / height_i change.
// Reset  : rst_n_i, synchronous, active low. Reset values = adult, 170 cm.
// ============================================================================
`timescale 1ns / 1ps

module fall_thresh_lut (
    input  wire        clk_i,
    input  wire        rst_n_i,
    input  wire [1:0]  mode_i,       // 0 adult, 1 elderly, 2 sport (bt_cmd_parser)
    input  wire [7:0]  height_i,     // cm
    output reg  [23:0] lft_sq_o  = 24'd32041,   // free-fall threshold, (g*256)^2
    output reg  [23:0] uft_sq_o  = 24'd200704,  // impact threshold, (g*256)^2
    output reg  [7:0]  ff_min_o  = 8'd5,        // shortest free fall, samples (10 ms)
    output reg  [7:0]  window_o  = 8'd53,       // free fall -> impact window, samples
    output reg  [8:0]  lft_cg_o  = 9'd70,       // free-fall threshold, 0.01 g (report only)
    output reg  [8:0]  uft_cg_o  = 9'd175,      // impact threshold, 0.01 g (report only)
    output reg  [2:0]  band_o    = 3'd3         // height band index 0..4 (report only)
);

    localparam [1:0] MODE_ADULT   = 2'b00;
    localparam [1:0] MODE_ELDERLY = 2'b01;
    localparam [1:0] MODE_SPORT   = 2'b10;

    // ---- Height band ---------------------------------------------------------
    localparam [7:0] HEIGHT_B1 = 8'd150;     // band 1 starts here
    localparam [7:0] HEIGHT_B2 = 8'd160;
    localparam [7:0] HEIGHT_B3 = 8'd170;
    localparam [7:0] HEIGHT_B4 = 8'd180;

    wire [2:0] band = (height_i < HEIGHT_B1) ? 3'd0 :
                      (height_i < HEIGHT_B2) ? 3'd1 :
                      (height_i < HEIGHT_B3) ? 3'd2 :
                      (height_i < HEIGHT_B4) ? 3'd3 : 3'd4;

    // 2'b11 is folded to adult
    wire [1:0] mode = (mode_i == 2'b11) ? MODE_ADULT : mode_i;

    // ---- Table (combinational), registered below --------------------------
    // Free-fall threshold depends on the mode only.
    //                       g      g*256   squared
    //   elderly           0.75     192     36864   (2026-12-13, was 0.70)
    //   adult             0.70     179     32041   (2026-12-09, was 0.60)
    //   sport             0.50     128     16384
    reg [23:0] lft_sq;
    reg [8:0]  lft_cg;
    always @(*) begin
        case (mode)
            MODE_ELDERLY: begin lft_sq = 24'd36864; lft_cg = 9'd75; end
            MODE_SPORT:   begin lft_sq = 24'd16384; lft_cg = 9'd50; end
            default:      begin lft_sq = 24'd32041; lft_cg = 9'd70; end
        endcase
    end

    // Impact threshold, shortest free fall and window depend on the height
    // band and the mode ({band, mode}). Since 2026-12-13 from the 2 x 5
    // interpolated spreadsheet (adult and elderly); sport = old estimates.
    // uft_sq = round(uft_cg * 2.56)^2
    //             adult                     elderly
    //   band   UFT g  ff_min  window     UFT g  ff_min  window
    //    0     1.60     4      45        1.45     3      51
    //    1     1.65     4      48        1.50     3      54
    //    2     1.70     5      50        1.55     4      56
    //    3     1.75     5      53        1.60     4      59
    //    4     1.80     6      56        1.65     5      62
    reg [23:0] uft_sq;
    reg [8:0]  uft_cg;
    reg [7:0]  ff_min;
    reg [7:0]  window;
    always @(*) begin
        case ({band, mode})
            // band 0: < 150 cm
            {3'd0, MODE_ELDERLY}: begin uft_cg = 9'd145; uft_sq = 24'd137641; ff_min = 8'd3;  window = 8'd51; end
            {3'd0, MODE_ADULT}:   begin uft_cg = 9'd160; uft_sq = 24'd168100; ff_min = 8'd4;  window = 8'd45; end
            {3'd0, MODE_SPORT}:   begin uft_cg = 9'd320; uft_sq = 24'd670761; ff_min = 8'd9;  window = 8'd45; end
            // band 1: 150-159 cm
            {3'd1, MODE_ELDERLY}: begin uft_cg = 9'd150; uft_sq = 24'd147456; ff_min = 8'd3;  window = 8'd54; end
            {3'd1, MODE_ADULT}:   begin uft_cg = 9'd165; uft_sq = 24'd178084; ff_min = 8'd4;  window = 8'd48; end
            {3'd1, MODE_SPORT}:   begin uft_cg = 9'd335; uft_sq = 24'd736164; ff_min = 8'd10; window = 8'd48; end
            // band 2: 160-169 cm
            {3'd2, MODE_ELDERLY}: begin uft_cg = 9'd155; uft_sq = 24'd157609; ff_min = 8'd4;  window = 8'd56; end
            {3'd2, MODE_ADULT}:   begin uft_cg = 9'd170; uft_sq = 24'd189225; ff_min = 8'd5;  window = 8'd50; end
            {3'd2, MODE_SPORT}:   begin uft_cg = 9'd350; uft_sq = 24'd802816; ff_min = 8'd10; window = 8'd50; end
            // band 3: 170-179 cm
            {3'd3, MODE_ELDERLY}: begin uft_cg = 9'd160; uft_sq = 24'd168100; ff_min = 8'd4;  window = 8'd59; end
            {3'd3, MODE_ADULT}:   begin uft_cg = 9'd175; uft_sq = 24'd200704; ff_min = 8'd5;  window = 8'd53; end
            {3'd3, MODE_SPORT}:   begin uft_cg = 9'd365; uft_sq = 24'd872356; ff_min = 8'd11; window = 8'd53; end
            // band 4: >= 180 cm
            {3'd4, MODE_ELDERLY}: begin uft_cg = 9'd165; uft_sq = 24'd178084; ff_min = 8'd5;  window = 8'd62; end
            {3'd4, MODE_ADULT}:   begin uft_cg = 9'd180; uft_sq = 24'd212521; ff_min = 8'd6;  window = 8'd56; end
            {3'd4, MODE_SPORT}:   begin uft_cg = 9'd380; uft_sq = 24'd946729; ff_min = 8'd12; window = 8'd56; end
            // unreachable (band <= 4, mode != 3); same as adult 170-179 cm
            default:              begin uft_cg = 9'd175; uft_sq = 24'd200704; ff_min = 8'd5;  window = 8'd53; end
        endcase
    end

    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            lft_sq_o <= 24'd32041;
            uft_sq_o <= 24'd200704;
            ff_min_o <= 8'd5;
            window_o <= 8'd53;
            lft_cg_o <= 9'd70;
            uft_cg_o <= 9'd175;
            band_o   <= 3'd3;
        end else begin
            lft_sq_o <= lft_sq;
            uft_sq_o <= uft_sq;
            ff_min_o <= ff_min;
            window_o <= window;
            lft_cg_o <= lft_cg;
            uft_cg_o <= uft_cg;
            band_o   <= band;
        end
    end

endmodule
