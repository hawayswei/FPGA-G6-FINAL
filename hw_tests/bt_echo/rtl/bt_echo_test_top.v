// -----------------------------------------------------------------------------
// Module : bt_echo_test_top
// Owner  : integrator (hardware test, not part of guardian_top)
// Purpose: Bluetooth module check on BOTH Pmod A rows at 9600 8N1.
//            bottom row: TX W18 (pin 9) sends "BOT n" + CR LF every second,
//                        RX W19 (pin 10) is echoed back on W18
//            top row   : TX Y16 (pin 3) sends "TOP n" + CR LF every second,
//                        RX Y17 (pin 4) is echoed back on Y16
//          The phone text tells which row is really wired.
//            LD0 heartbeat, LD1 lit 0.2 s after a byte from W19 (bottom),
//            LD2 lit 0.2 s after a byte from Y17 (top), LD3 = BTN3 reset.
// Clock  : clk_i 125 MHz
// Reset  : btn_i[3] (active high button), synchronous
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module bt_echo_test_top (
    input  wire       clk_i,
    input  wire [3:0] btn_i,
    output wire [3:0] led_o,
    output wire       bot_tx_o,
    input  wire       bot_rx_i,
    output wire       top_tx_o,
    input  wire       top_rx_i
);
    wire rst_n = ~btn_i[3];

    reg [26:0] sec_cnt = 27'd0;
    reg        tick    = 1'b0;
    reg [3:0]  num     = 4'd0;
    always @(posedge clk_i) begin
        tick <= 1'b0;
        if (sec_cnt == 27'd124_999_999) begin
            sec_cnt <= 27'd0;
            tick    <= 1'b1;
            num     <= (num == 4'd9) ? 4'd0 : num + 4'd1;
        end else begin
            sec_cnt <= sec_cnt + 27'd1;
        end
    end

    wire bot_act, top_act;
    bt_echo_lane #(.TAG0("B"), .TAG1("O"), .TAG2("T")) u_bot (
        .clk_i (clk_i), .rst_n_i (rst_n), .tick_i (tick), .num_i (num),
        .rx_i (bot_rx_i), .tx_o (bot_tx_o), .act_o (bot_act)
    );
    bt_echo_lane #(.TAG0("T"), .TAG1("O"), .TAG2("P")) u_top (
        .clk_i (clk_i), .rst_n_i (rst_n), .tick_i (tick), .num_i (num),
        .rx_i (top_rx_i), .tx_o (top_tx_o), .act_o (top_act)
    );

    assign led_o[0] = sec_cnt[26];
    assign led_o[1] = bot_act;
    assign led_o[2] = top_act;
    assign led_o[3] = btn_i[3];
endmodule
