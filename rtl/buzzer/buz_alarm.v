// -----------------------------------------------------------------------------
// Module : buz_alarm
// Owner  : integrator
// Purpose: Buzzer patterns for the Invisible Guardian. The buzzer is a Seeed
//          Grove Buzzer v1.3 (active type: sounds while SIG is high), see
//          hw_tests/buzzer.
//            normal : silent
//            ASK    : short beep ASK_ON_CYC at the start of every
//                     ASK_PERIOD_CYC ("Are you OK?", 10 s to answer)
//            ALARM  : on/off ALARM_ON_CYC / ALARM_OFF_CYC until cleared
//          mute_i = 1 silences the output (patterns keep running).
//          Each state starts its pattern from the beginning, so the first
//          beep comes immediately.
// Clock  : clk_i 125 MHz
// Reset  : rst_n_i synchronous, active low (output off)
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps

module buz_alarm #(
    parameter ASK_PERIOD_CYC = 125_000_000, // 1 s
    parameter ASK_ON_CYC     = 12_500_000,  // 100 ms beep
    parameter ALARM_ON_CYC   = 31_250_000,  // 250 ms on
    parameter ALARM_OFF_CYC  = 31_250_000,  // 250 ms off
    parameter SIG_ACTIVE_LOW = 0            // 1 for low-level trigger modules
) (
    input  wire       clk_i,
    input  wire       rst_n_i,
    input  wire [1:0] sys_state_i,          // 0 normal, 1 ASK, 2 ALARM
    input  wire       mute_i,
    output reg        sig_o = 1'b0,         // to the buzzer SIG pin
    output wire       sound_o               // pattern before the mute (LED)
);
    localparam ALARM_PERIOD_CYC = ALARM_ON_CYC + ALARM_OFF_CYC;

    reg [1:0]  last_state = 2'd0;
    reg [27:0] cnt        = 28'd0;
    reg        on         = 1'b0;

    always @(posedge clk_i) begin
        if (!rst_n_i) begin
            last_state <= 2'd0;
            cnt        <= 28'd0;
            on         <= 1'b0;
            sig_o      <= SIG_ACTIVE_LOW ? 1'b1 : 1'b0;
        end else begin
            last_state <= sys_state_i;
            if (sys_state_i != last_state) begin
                cnt <= 28'd0;
            end else if (sys_state_i == 2'd1) begin
                cnt <= (cnt == ASK_PERIOD_CYC - 1) ? 28'd0 : cnt + 28'd1;
            end else if (sys_state_i == 2'd2) begin
                cnt <= (cnt == ALARM_PERIOD_CYC - 1) ? 28'd0 : cnt + 28'd1;
            end else begin
                cnt <= 28'd0;
            end

            case (sys_state_i)
                2'd1:    on <= (sys_state_i == last_state) && (cnt < ASK_ON_CYC);
                2'd2:    on <= (sys_state_i == last_state) && (cnt < ALARM_ON_CYC);
                default: on <= 1'b0;
            endcase
            sig_o <= (on & ~mute_i) ^ (SIG_ACTIVE_LOW != 0);
        end
    end

    assign sound_o = on;
endmodule
