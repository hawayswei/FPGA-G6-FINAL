## ============================================================================
## board_pynqz2.xdc - base constraints for the PYNQ-Z2 board
## Owner : integrator (only the integrator edits constraint files)
## Source: pin locations copied from the course file "PYNQ-Z2 v1.0.xdc".
##         Port names follow the team convention (_i / _o) and must match
##         the ports of rtl/top/guardian_top.v.
## Rule  : Subsystem pins go in their own file (acl2.xdc, tmp3.xdc, oled.xdc,
##         bt.xdc ...). Do not add them here.
## ============================================================================

## 125 MHz system clock
set_property -dict { PACKAGE_PIN H16 IOSTANDARD LVCMOS33 } [get_ports { sysclk_i }]
create_clock -add -name sys_clk_pin -period 8.00 -waveform {0 4} [get_ports { sysclk_i }]

## Push buttons
set_property -dict { PACKAGE_PIN D19 IOSTANDARD LVCMOS33 } [get_ports { btn_i[0] }]
set_property -dict { PACKAGE_PIN D20 IOSTANDARD LVCMOS33 } [get_ports { btn_i[1] }]
set_property -dict { PACKAGE_PIN L20 IOSTANDARD LVCMOS33 } [get_ports { btn_i[2] }]
set_property -dict { PACKAGE_PIN L19 IOSTANDARD LVCMOS33 } [get_ports { btn_i[3] }]

## User LEDs
set_property -dict { PACKAGE_PIN R14 IOSTANDARD LVCMOS33 } [get_ports { led_o[0] }]
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports { led_o[1] }]
set_property -dict { PACKAGE_PIN N16 IOSTANDARD LVCMOS33 } [get_ports { led_o[2] }]
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports { led_o[3] }]

## Buttons and LEDs are slow, asynchronous I/O: do not time them
set_false_path -from [get_ports { btn_i[*] }]
set_false_path -to   [get_ports { led_o[*] }]

## Slide switches
set_property -dict { PACKAGE_PIN M20 IOSTANDARD LVCMOS33 } [get_ports { sw_i[0] }]
set_property -dict { PACKAGE_PIN M19 IOSTANDARD LVCMOS33 } [get_ports { sw_i[1] }]
set_false_path -from [get_ports { sw_i[*] }]

## RGB LEDs: LD4 (all colors), LD5 (red = buzzer SIG mirror, blue = fall busy)
set_property -dict { PACKAGE_PIN N15 IOSTANDARD LVCMOS33 } [get_ports { led4_r_o }]
set_property -dict { PACKAGE_PIN G17 IOSTANDARD LVCMOS33 } [get_ports { led4_g_o }]
set_property -dict { PACKAGE_PIN L15 IOSTANDARD LVCMOS33 } [get_ports { led4_b_o }]
set_property -dict { PACKAGE_PIN M15 IOSTANDARD LVCMOS33 } [get_ports { led5_r_o }]
set_property -dict { PACKAGE_PIN G14 IOSTANDARD LVCMOS33 } [get_ports { led5_b_o }]
set_false_path -to [get_ports { led4_r_o led4_g_o led4_b_o led5_r_o led5_b_o }]
