// -----------------------------------------------------------------------------
// Module : bt_echo_lane
// Owner  : integrator (hardware test, not part of guardian_top)
// Purpose: One UART lane for bt_echo_test_top: sends "<TAG> n" CR LF on
//          tick_i, echoes every received byte, act_o high 0.2 s after RX.
// Clock  : clk_i 125 MHz
// Reset  : rst_n_i synchronous, active low
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module bt_echo_lane #(
    parameter [7:0] TAG0 = "B",
    parameter [7:0] TAG1 = "O",
    parameter [7:0] TAG2 = "T"
) (
    input  wire       clk_i,
    input  wire       rst_n_i,
    input  wire       tick_i,
    input  wire [3:0] num_i,
    input  wire       rx_i,
    output wire       tx_o,
    output wire       act_o
);
    wire [7:0] rx_data;
    wire       rx_valid;
    bt_uart_rx u_rx (.clk_i(clk_i), .rst_n_i(rst_n_i), .rx_i(rx_i),
                     .data_o(rx_data), .valid_o(rx_valid));

    reg  [24:0] act_cnt = 25'd0;
    always @(posedge clk_i) begin
        if (rx_valid)         act_cnt <= 25'd25_000_000;
        else if (act_cnt != 0) act_cnt <= act_cnt - 25'd1;
    end
    assign act_o = (act_cnt != 0);

    reg  [2:0] msg_idx  = 3'd0;   // 0 = idle, 1..7 = next message byte
    reg        echo_pend = 1'b0;
    reg  [7:0] echo_byte = 8'h00;
    reg        start    = 1'b0;
    reg  [7:0] data     = 8'h00;
    wire       busy;

    always @(posedge clk_i) begin
        start <= 1'b0;
        if (!rst_n_i) begin
            msg_idx   <= 3'd0;
            echo_pend <= 1'b0;
        end else begin
            if (rx_valid) begin
                echo_pend <= 1'b1;
                echo_byte <= rx_data;
            end
            if (tick_i && msg_idx == 3'd0) msg_idx <= 3'd1;
            if (!busy && !start) begin
                if (echo_pend && !rx_valid) begin
                    echo_pend <= 1'b0;
                    data      <= echo_byte;
                    start     <= 1'b1;
                end else if (msg_idx != 3'd0) begin
                    start <= 1'b1;
                    case (msg_idx)
                        3'd1: data <= TAG0;
                        3'd2: data <= TAG1;
                        3'd3: data <= TAG2;
                        3'd4: data <= " ";
                        3'd5: data <= 8'h30 + {4'h0, num_i};
                        3'd6: data <= 8'h0D;
                        default: data <= 8'h0A;
                    endcase
                    msg_idx <= (msg_idx == 3'd7) ? 3'd0 : msg_idx + 3'd1;
                end
            end
        end
    end

    bt_uart_tx u_tx (.clk_i(clk_i), .rst_n_i(rst_n_i), .start_i(start),
                     .data_i(data), .tx_o(tx_o), .busy_o(busy));
endmodule
