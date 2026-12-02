// -----------------------------------------------------------------------------
// Module : lcd_peak_meter
// Owner  : integrator
// Purpose: Remember how hard the last detected fall hit, for the LCD.
//          - While fall_detect is busy (state_i != IDLE), keep the largest
//            squared magnitude mag_sq_i of the samples (the impact sample is
//            seen while the detector is still ARMED).
//          - On fall_i (one-clock pulse when a fall is reported), latch that
//            peak and the impact threshold uft_sq_i in use at that moment.
//          - A small sequential integer square root (12 bits, 3 clocks each) turns both
//            latched squared values into magnitudes in LSB (1 g = 256):
//            peak_o, thr_o. They change only after a new fall.
// Clock  : clk_i 125 MHz
// Reset  : rst_n_i synchronous, active low
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module lcd_peak_meter (
    input  wire        clk_i,
    input  wire        rst_n_i,
    input  wire        mag_valid_i,     // one clock per sample (fall_detect)
    input  wire [23:0] mag_sq_i,        // squared magnitude, (g*256)^2
    input  wire [2:0]  state_i,         // fall_detect state, 0 = IDLE
    input  wire [23:0] uft_sq_i,        // impact threshold, (g*256)^2
    input  wire        fall_i,          // one-clock fall pulse
    output reg  [11:0] peak_o = 12'd0,  // sqrt of the latched peak, LSB
    output reg  [11:0] thr_o  = 12'd0   // sqrt of the latched threshold, LSB
);
    reg [23:0] run_sq  = 24'd0;         // peak of the current detector run
    reg [23:0] peak_sq = 24'd0;         // latched at the last fall
    reg [23:0] thr_sq  = 24'd0;

    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            run_sq  <= 24'd0;
            peak_sq <= 24'd0;
            thr_sq  <= 24'd0;
        end else begin
            if (mag_valid_i) begin
                if (state_i == 3'd0)
                    run_sq <= 24'd0;
                else if (mag_sq_i > run_sq)
                    run_sq <= mag_sq_i;
            end
            if (fall_i) begin
                peak_sq <= run_sq;
                thr_sq  <= uft_sq_i;
            end
        end
    end

    // ---- sequential square root, alternating between peak and threshold ----
    // Digit-by-digit method, 12 result bits. Each bit takes 3 clocks so the
    // multiplier sits between registers (one step in one clock missed the
    // 8 ns period by 1.7 ns):
    //   ph 0: tryr_r  <= root | bit          (bit = 1 << (11 - step))
    //   ph 1: trysq_r <= tryr_r * tryr_r
    //   ph 2: if (trysq_r <= rem) root <= tryr_r; next bit
    // rem is loaded from the selected value before bit 11 is tried.
    reg        sel     = 1'b0;          // 0 = peak, 1 = threshold
    reg [3:0]  step    = 4'd0;
    reg [1:0]  ph      = 2'd0;
    reg [23:0] rem     = 24'd0;
    reg [11:0] root    = 12'd0;
    reg [11:0] tryr_r  = 12'd0;
    reg [23:0] trysq_r = 24'd0;

    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            sel     <= 1'b0;
            step    <= 4'd0;
            ph      <= 2'd0;
            rem     <= 24'd0;
            root    <= 12'd0;
            tryr_r  <= 12'd0;
            trysq_r <= 24'd0;
            peak_o  <= 12'd0;
            thr_o   <= 12'd0;
        end else begin
            case (ph)
                2'd0: begin
                    if (step == 4'd0) rem <= sel ? thr_sq : peak_sq;
                    tryr_r <= root | (12'd1 << (4'd11 - step));
                    ph     <= 2'd1;
                end
                2'd1: begin
                    trysq_r <= tryr_r * tryr_r;
                    ph      <= 2'd2;
                end
                default: begin
                    ph <= 2'd0;
                    if (step == 4'd11) begin
                        if (sel) thr_o  <= (trysq_r <= rem) ? tryr_r : root;
                        else     peak_o <= (trysq_r <= rem) ? tryr_r : root;
                        sel  <= ~sel;
                        step <= 4'd0;
                        root <= 12'd0;
                    end else begin
                        if (trysq_r <= rem) root <= tryr_r;
                        step <= step + 4'd1;
                    end
                end
            endcase
        end
    end
endmodule
