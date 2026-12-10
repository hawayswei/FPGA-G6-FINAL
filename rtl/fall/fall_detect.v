// ============================================================================
// Module : fall_detect
// Owner  : integrator
// Purpose: Threshold-based fall detection from 3-axis acceleration only.
//          Works on the squared magnitude m = x^2 + y^2 + z^2 (no square root).
//          Phases, advanced once per sample:
//            IDLE   : m < lft_sq_i for ff_min_i samples in a row
//                     (free fall) -> ARMED
//            ARMED  : m > uft_sq_i within window_i samples (impact) -> SETTLE
//                     window expires without impact -> IDLE
//            SETTLE : wait SETTLE_SAMPLES for the bouncing to end
//            STILL  : for STILL_SAMPLES count samples whose m is outside
//                     [STILL_LO_SQ, STILL_HI_SQ] (not resting at about 1 g)
//            EVAL   : fall if bad samples <= STILL_MAX_BAD, and (only when
//                     posture_en_i = 1) the gravity direction changed against
//                     EVERY reference snapshot: max over the snapshots of
//                     dot(snapshot, average now) < POSTURE_DOT_MAX
//          Reference snapshots (2026-12-10): while IDLE the gravity estimate
//          is stored every SNAP_PERIOD samples in a shift register of
//          REF_SKIP + NREF entries; the NREF oldest ones (1.0 .. 2.5 s before
//          the free fall with the defaults) are compared. Using several
//          snapshots removes the dependence on when the single snapshot of the
//          old design happened to be taken, and rejects sitting down, jumping
//          and reaching up, after which the arm returns close to one of its
//          earlier directions. Zero snapshots (just after reset) never block.
//          fall_o is a one-cycle pulse.
// Units  : 1 g = 256 LSB (GY-521 through acl_gy521), so 1 g^2 = 65536.
//          Sample rate 100 Hz, so 100 samples = 1 s.
// Model  : tools/fall_model.py is a bit-exact Python copy of this file.
//          Change both together, then run tools/gen_fall_vectors.py and
//          sim/fall/tb_fall_detect.v.
// Clock  : clk_i (125 MHz system clock).
// Reset  : rst_n_i, synchronous, active low.
// ============================================================================
`timescale 1ns / 1ps

module fall_detect #(
    parameter               SETTLE_SAMPLES  = 100,        // 1 s
    parameter               STILL_SAMPLES   = 200,        // 2 s
    parameter               STILL_MAX_BAD   = 30,         // tolerated moving samples in STILL
    parameter [23:0]        STILL_LO_SQ     = 24'd42025,  // (0.8 g)^2 = 205^2
    parameter [23:0]        STILL_HI_SQ     = 24'd94249,  // (1.2 g)^2 = 307^2
    parameter signed [31:0] POSTURE_DOT_MAX = 32'sd46341, // cos(45 deg) * (1 g)^2
    parameter               SNAP_PERIOD     = 25,         // samples between gravity snapshots (0.25 s)
    parameter               REF_SKIP        = 4,          // newest snapshots not compared (< 1 s)
    parameter               NREF            = 6,          // snapshots compared (max 15)
    parameter               AVG_SHIFT       = 5           // gravity low-pass: 2^5 samples
) (
    input  wire               clk_i,
    input  wire               rst_n_i,
    input  wire               sample_valid_i,   // one-cycle pulse per sample
    input  wire signed [15:0] accel_x_i,
    input  wire signed [15:0] accel_y_i,
    input  wire signed [15:0] accel_z_i,
    input  wire [23:0]        lft_sq_i,         // lower (free-fall) threshold, squared
    input  wire [23:0]        uft_sq_i,         // upper (impact) threshold, squared
    input  wire [7:0]         window_i,         // samples allowed between free fall and impact
    input  wire [7:0]         ff_min_i,         // free-fall samples in a row that arm the detector
    input  wire               posture_en_i,     // 1 = also require a posture change
    output reg                fall_o      = 1'b0,
    output reg  [2:0]         state_o     = 3'd0,
    output reg  [23:0]        mag_sq_o    = 24'd0,
    output reg                mag_valid_o = 1'b0  // two cycles after sample_valid_i
);

    localparam [2:0] ST_IDLE   = 3'd0;
    localparam [2:0] ST_ARMED  = 3'd1;
    localparam [2:0] ST_SETTLE = 3'd2;
    localparam [2:0] ST_STILL  = 3'd3;
    localparam [2:0] ST_EVAL   = 3'd4;

    // ---- Stage 1: squared magnitude, saturated to 24 bits -------------------
    // Two register stages (products, then sum) so the multipliers meet timing.
    // Samples are 10 ms apart, so the extra clock does not matter.
    reg signed [15:0] x_r = 16'sd0, y_r = 16'sd0, z_r = 16'sd0;
    reg signed [31:0] xx_r = 32'sd0, yy_r = 32'sd0, zz_r = 32'sd0;
    reg               sq_valid_r = 1'b0;
    wire       [33:0] sum_sq = {2'b00, xx_r} + {2'b00, yy_r} + {2'b00, zz_r};

    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            mag_sq_o    <= 24'd0;
            mag_valid_o <= 1'b0;
            sq_valid_r  <= 1'b0;
            x_r <= 16'sd0; y_r <= 16'sd0; z_r <= 16'sd0;
            xx_r <= 32'sd0; yy_r <= 32'sd0; zz_r <= 32'sd0;
        end else begin
            sq_valid_r  <= sample_valid_i;
            mag_valid_o <= sq_valid_r;
            if (sample_valid_i) begin
                xx_r <= accel_x_i * accel_x_i;
                yy_r <= accel_y_i * accel_y_i;
                zz_r <= accel_z_i * accel_z_i;
                x_r <= accel_x_i; y_r <= accel_y_i; z_r <= accel_z_i;
            end
            if (sq_valid_r)
                mag_sq_o <= (|sum_sq[33:24]) ? 24'hFFFFFF : sum_sq[23:0];
        end
    end

    // ---- Gravity estimate: low-pass with AVG_SHIFT fractional bits ----------
    reg signed [23:0] acc_x_r = 24'sd0, acc_y_r = 24'sd0, acc_z_r = 24'sd0;
    wire signed [23:0] avg_x = acc_x_r >>> AVG_SHIFT;
    wire signed [23:0] avg_y = acc_y_r >>> AVG_SHIFT;
    wire signed [23:0] avg_z = acc_z_r >>> AVG_SHIFT;

    wire signed [15:0] avg_x16 = avg_x[15:0];
    wire signed [15:0] avg_y16 = avg_y[15:0];
    wire signed [15:0] avg_z16 = avg_z[15:0];

    // Snapshots of the gravity estimate taken while idle, index 0 = newest
    localparam NSNAP = REF_SKIP + NREF;
    reg signed [15:0] snap_x_r [0:NSNAP-1];
    reg signed [15:0] snap_y_r [0:NSNAP-1];
    reg signed [15:0] snap_z_r [0:NSNAP-1];
    integer k, j;
    initial begin
        for (k = 0; k < NSNAP; k = k + 1) begin
            snap_x_r[k] = 16'sd0; snap_y_r[k] = 16'sd0; snap_z_r[k] = 16'sd0;
        end
    end

    // Largest dot product of the current estimate and the compared snapshots.
    // After every sample (mag_valid_o) the NREF snapshots are scanned one per
    // clock through a 4-stage pipeline: select, multiply, sum, running max.
    // max_dot_r is ready NREF + 4 clocks after the sample, long before the
    // next sample (1.25 million clocks later) uses it.
    reg [3:0]         scan_idx_r = 4'd0;
    reg               scan_run_r = 1'b0;
    reg signed [15:0] sel_x_r = 16'sd0, sel_y_r = 16'sd0, sel_z_r = 16'sd0;
    reg               s0_v_r = 1'b0, s0_first_r = 1'b0, s0_last_r = 1'b0;
    reg               s1_v_r = 1'b0, s1_first_r = 1'b0, s1_last_r = 1'b0;
    reg               s2_v_r = 1'b0, s2_first_r = 1'b0, s2_last_r = 1'b0;
    reg signed [31:0] dx_r = 32'sd0, dy_r = 32'sd0, dz_r = 32'sd0;
    reg signed [47:0] dot_r     = 48'sd0;
    reg signed [47:0] run_max_r = 48'sd0;
    reg signed [47:0] max_dot_r = 48'sd0;
    wire signed [47:0] new_max = (s2_first_r || dot_r > run_max_r) ? dot_r : run_max_r;

    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            scan_run_r <= 1'b0;
            scan_idx_r <= 4'd0;
        end else if (mag_valid_o) begin
            scan_run_r <= 1'b1;              // the low-pass and snapshots update now
            scan_idx_r <= 4'd0;
        end else if (scan_run_r) begin
            if (scan_idx_r == NREF - 1) scan_run_r <= 1'b0;
            else                        scan_idx_r <= scan_idx_r + 4'd1;
        end
    end

    always @(posedge clk_i) begin
        // stage 0: select a snapshot
        s0_v_r     <= scan_run_r;
        s0_first_r <= (scan_idx_r == 4'd0);
        s0_last_r  <= (scan_idx_r == NREF - 1);
        sel_x_r    <= snap_x_r[REF_SKIP + scan_idx_r];
        sel_y_r    <= snap_y_r[REF_SKIP + scan_idx_r];
        sel_z_r    <= snap_z_r[REF_SKIP + scan_idx_r];
        // stage 1: products
        s1_v_r <= s0_v_r; s1_first_r <= s0_first_r; s1_last_r <= s0_last_r;
        dx_r   <= sel_x_r * avg_x16;
        dy_r   <= sel_y_r * avg_y16;
        dz_r   <= sel_z_r * avg_z16;
        // stage 2: sum
        s2_v_r <= s1_v_r; s2_first_r <= s1_first_r; s2_last_r <= s1_last_r;
        dot_r  <= dx_r + dy_r + dz_r;
        // stage 3: running maximum
        if (s2_v_r) begin
            run_max_r <= new_max;
            if (s2_last_r) max_dot_r <= new_max;
        end
    end

    // ---- Stage 2: detector FSM, one step per sample -------------------------
    reg [7:0]  ff_cnt_r   = 8'd0;
    reg [7:0]  win_cnt_r  = 8'd0;
    reg [15:0] cnt_r      = 16'd0;
    reg [15:0] bad_cnt_r  = 16'd0;
    reg [15:0] snap_cnt_r = 16'd0;

    wire low_m   = (mag_sq_o < lft_sq_i);
    wire high_m  = (mag_sq_o > uft_sq_i);
    wire moving  = (mag_sq_o < STILL_LO_SQ) || (mag_sq_o > STILL_HI_SQ);

    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            fall_o    <= 1'b0;
            state_o   <= ST_IDLE;
            ff_cnt_r  <= 8'd0;
            win_cnt_r <= 8'd0;
            cnt_r     <= 16'd0;
            bad_cnt_r <= 16'd0;
            snap_cnt_r <= 16'd0;
            acc_x_r <= 24'sd0; acc_y_r <= 24'sd0; acc_z_r <= 24'sd0;
            for (j = 0; j < NSNAP; j = j + 1) begin
                snap_x_r[j] <= 16'sd0; snap_y_r[j] <= 16'sd0; snap_z_r[j] <= 16'sd0;
            end
        end else begin
            fall_o <= 1'b0;
            if (mag_valid_o) begin
                // gravity low-pass (uses the sample latched in stage 1)
                acc_x_r <= acc_x_r + x_r - avg_x;
                acc_y_r <= acc_y_r + y_r - avg_y;
                acc_z_r <= acc_z_r + z_r - avg_z;

                case (state_o)
                    ST_IDLE: begin
                        // periodic gravity snapshots into the shift register
                        if (snap_cnt_r == SNAP_PERIOD - 1) begin
                            snap_cnt_r  <= 16'd0;
                            snap_x_r[0] <= avg_x16; snap_y_r[0] <= avg_y16; snap_z_r[0] <= avg_z16;
                            for (j = 1; j < NSNAP; j = j + 1) begin
                                snap_x_r[j] <= snap_x_r[j-1];
                                snap_y_r[j] <= snap_y_r[j-1];
                                snap_z_r[j] <= snap_z_r[j-1];
                            end
                        end else begin
                            snap_cnt_r <= snap_cnt_r + 16'd1;
                        end

                        if (low_m) begin
                            if (ff_cnt_r + 8'd1 >= ff_min_i) begin
                                state_o   <= ST_ARMED;
                                win_cnt_r <= window_i;
                                ff_cnt_r  <= 8'd0;
                            end else begin
                                ff_cnt_r <= ff_cnt_r + 8'd1;
                            end
                        end else begin
                            ff_cnt_r <= 8'd0;
                        end
                    end

                    ST_ARMED: begin
                        if (high_m) begin
                            state_o <= ST_SETTLE;
                            cnt_r   <= SETTLE_SAMPLES;
                        end else if (low_m) begin
                            win_cnt_r <= window_i;            // still falling
                        end else if (win_cnt_r == 8'd0) begin
                            state_o <= ST_IDLE;
                        end else begin
                            win_cnt_r <= win_cnt_r - 8'd1;
                        end
                    end

                    ST_SETTLE: begin
                        if (cnt_r <= 16'd1) begin
                            state_o   <= ST_STILL;
                            cnt_r     <= STILL_SAMPLES;
                            bad_cnt_r <= 16'd0;
                        end else begin
                            cnt_r <= cnt_r - 16'd1;
                        end
                    end

                    ST_STILL: begin
                        if (moving && bad_cnt_r != 16'hFFFF)
                            bad_cnt_r <= bad_cnt_r + 16'd1;
                        if (cnt_r <= 16'd1) state_o <= ST_EVAL;
                        else                cnt_r   <= cnt_r - 16'd1;
                    end

                    ST_EVAL: begin
                        if (bad_cnt_r <= STILL_MAX_BAD &&
                            (!posture_en_i || max_dot_r < POSTURE_DOT_MAX))
                            fall_o <= 1'b1;
                        state_o    <= ST_IDLE;
                        snap_cnt_r <= 16'd0;
                    end

                    default: state_o <= ST_IDLE;
                endcase
            end
        end
    end

endmodule
