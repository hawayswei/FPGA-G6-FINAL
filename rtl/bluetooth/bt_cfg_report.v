// ============================================================================
// Module : bt_cfg_report
// Owner  : member-b (new; wiring into guardian_top is done by the integrator)
// Purpose: Answer the tablet's query command '?' with the settings now in
//          use, as one text line:
//
//              CFG E H170 L0.70 U2.50 F007 W053<CR><LF>
//
//            E     mode letter: E elderly, A adult, S sport
//            H170  height in cm
//            L0.70 free-fall threshold in g
//            U2.50 impact threshold in g
//            F007  shortest free fall in samples (10 ms each)
//            W053  free fall -> impact window in samples
//
//          The values are copied when the line starts, so a setting that
//          changes while the line is being sent does not mix two settings.
//
//          Sharing the UART line with bt_msg_tx:
//            * a report starts only while line_busy_i = 0 (connect
//              bt_msg_tx.busy_o, which is also 1 while messages are pending);
//            * busy_o is 1 for the whole report; connect it to the hold
//              input of bt_msg_tx so that no alert starts in the middle of
//              the report;
//            * both tx outputs idle high, so the top level ANDs them.
//          A query that arrives while busy is remembered and answered after.
// Clock  : clk_i (125 MHz system clock).
// Reset  : rst_n_i, synchronous, active low.
// ============================================================================
`timescale 1ns / 1ps

module bt_cfg_report #(
    parameter CLKS_PER_BIT = 13021      // 125 MHz / 9600 baud
) (
    input  wire       clk_i,
    input  wire       rst_n_i,
    input  wire       query_i,          // one-cycle pulse: send a report
    input  wire       line_busy_i,      // the other transmitter is using the line
    input  wire [1:0] mode_i,           // 0 elderly, 1 adult, 2 sport (3 shown as adult)
    input  wire [7:0] height_i,         // cm
    input  wire [8:0] lft_cg_i,         // 0.01 g
    input  wire [8:0] uft_cg_i,         // 0.01 g
    input  wire [7:0] ff_min_i,         // samples
    input  wire [7:0] window_i,         // samples
    output wire       tx_o,             // idle high
    output wire       busy_o
);

    localparam [5:0] MSG_LEN = 6'd34;   // characters including CR LF

    reg        pending_r  = 1'b0;
    reg        active_r   = 1'b0;
    reg [5:0]  idx_r      = 6'd0;
    reg        tx_start_r = 1'b0;
    reg [7:0]  tx_data_r  = 8'h00;
    wire       tx_busy;

    // snapshot of the settings, taken when a report starts
    reg [1:0]  mode_r   = 2'd1;
    reg [7:0]  height_r = 8'd0;
    reg [8:0]  lft_r    = 9'd0;
    reg [8:0]  uft_r    = 9'd0;
    reg [7:0]  ff_r     = 8'd0;
    reg [7:0]  win_r    = 8'd0;

    assign busy_o = active_r;

    bt_uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk_i   (clk_i),
        .rst_n_i (rst_n_i),
        .start_i (tx_start_r),
        .data_i  (tx_data_r),
        .tx_o    (tx_o),
        .busy_o  (tx_busy)
    );

    // ---- Decimal digits (values are at most 3 digits) ------------------------
    function [7:0] dig;                 // ASCII digit at position pos (2 = hundreds)
        input [9:0] value;
        input [1:0] pos;
        begin
            case (pos)
                2'd2:    dig = 8'h30 + (value / 10'd100);
                2'd1:    dig = 8'h30 + ((value / 10'd10) % 10'd10);
                default: dig = 8'h30 + (value % 10'd10);
            endcase
        end
    endfunction

    wire [7:0] mode_ch = (mode_r == 2'd0) ? "E" :
                         (mode_r == 2'd2) ? "S" : "A";

    // character idx of the line
    reg [7:0] ch;
    always @(*) begin
        case (idx_r)
            6'd0:  ch = "C";
            6'd1:  ch = "F";
            6'd2:  ch = "G";
            6'd3:  ch = " ";
            6'd4:  ch = mode_ch;
            6'd5:  ch = " ";
            6'd6:  ch = "H";
            6'd7:  ch = dig({2'b00, height_r}, 2'd2);
            6'd8:  ch = dig({2'b00, height_r}, 2'd1);
            6'd9:  ch = dig({2'b00, height_r}, 2'd0);
            6'd10: ch = " ";
            6'd11: ch = "L";
            6'd12: ch = dig({1'b0, lft_r}, 2'd2);
            6'd13: ch = ".";
            6'd14: ch = dig({1'b0, lft_r}, 2'd1);
            6'd15: ch = dig({1'b0, lft_r}, 2'd0);
            6'd16: ch = " ";
            6'd17: ch = "U";
            6'd18: ch = dig({1'b0, uft_r}, 2'd2);
            6'd19: ch = ".";
            6'd20: ch = dig({1'b0, uft_r}, 2'd1);
            6'd21: ch = dig({1'b0, uft_r}, 2'd0);
            6'd22: ch = " ";
            6'd23: ch = "F";
            6'd24: ch = dig({2'b00, ff_r}, 2'd2);
            6'd25: ch = dig({2'b00, ff_r}, 2'd1);
            6'd26: ch = dig({2'b00, ff_r}, 2'd0);
            6'd27: ch = " ";
            6'd28: ch = "W";
            6'd29: ch = dig({2'b00, win_r}, 2'd2);
            6'd30: ch = dig({2'b00, win_r}, 2'd1);
            6'd31: ch = dig({2'b00, win_r}, 2'd0);
            6'd32: ch = 8'h0D;
            default: ch = 8'h0A;
        endcase
    end

    wire tx_ready = !tx_busy && !tx_start_r;

    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            pending_r  <= 1'b0;
            active_r   <= 1'b0;
            idx_r      <= 6'd0;
            tx_start_r <= 1'b0;
            tx_data_r  <= 8'h00;
            mode_r     <= 2'd1;
            height_r   <= 8'd0;
            lft_r      <= 9'd0;
            uft_r      <= 9'd0;
            ff_r       <= 8'd0;
            win_r      <= 8'd0;
        end else begin
            tx_start_r <= 1'b0;
            if (query_i)
                pending_r <= 1'b1;

            if (!active_r) begin
                if ((pending_r || query_i) && !line_busy_i) begin
                    pending_r <= 1'b0;
                    active_r  <= 1'b1;
                    idx_r     <= 6'd0;
                    mode_r    <= mode_i;
                    height_r  <= height_i;
                    lft_r     <= lft_cg_i;
                    uft_r     <= uft_cg_i;
                    ff_r      <= ff_min_i;
                    win_r     <= window_i;
                end
            end else if (tx_ready) begin
                if (idx_r == MSG_LEN) begin
                    active_r <= 1'b0;           // last stop bit has been sent
                end else begin
                    tx_data_r  <= ch;
                    tx_start_r <= 1'b1;
                    idx_r      <= idx_r + 6'd1;
                end
            end
        end
    end

endmodule
