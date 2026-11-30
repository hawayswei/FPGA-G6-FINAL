## Buzzer module test on PYNQ-Z2 (xc7z020clg400-1)
## SIG goes to Arduino header AR4 (V15). Pmod A/B (main project) untouched.
## Do not use AR2 (U13): it is the PUDC_B pin. Not read by scripts/check.tcl.

set_property -dict { PACKAGE_PIN H16 IOSTANDARD LVCMOS33 } [get_ports { sysclk_i }]
create_clock -add -name sys_clk_pin -period 8.000 -waveform {0 4} [get_ports { sysclk_i }]

set_property -dict { PACKAGE_PIN D19 IOSTANDARD LVCMOS33 } [get_ports { btn_i[0] }]
set_property -dict { PACKAGE_PIN D20 IOSTANDARD LVCMOS33 } [get_ports { btn_i[1] }]
set_property -dict { PACKAGE_PIN L20 IOSTANDARD LVCMOS33 } [get_ports { btn_i[2] }]
set_property -dict { PACKAGE_PIN L19 IOSTANDARD LVCMOS33 } [get_ports { btn_i[3] }]
set_property -dict { PACKAGE_PIN M20 IOSTANDARD LVCMOS33 } [get_ports { sw_i[0] }]
set_property -dict { PACKAGE_PIN M19 IOSTANDARD LVCMOS33 } [get_ports { sw_i[1] }]

set_property -dict { PACKAGE_PIN R14 IOSTANDARD LVCMOS33 } [get_ports { led_o[0] }]
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports { led_o[1] }]
set_property -dict { PACKAGE_PIN N16 IOSTANDARD LVCMOS33 } [get_ports { led_o[2] }]
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports { led_o[3] }]

## Buzzer module pin SIG <- AR4
set_property -dict { PACKAGE_PIN V15 IOSTANDARD LVCMOS33 DRIVE 8 SLEW SLOW } [get_ports { buzzer_sig_o }]

## Slow asynchronous I/O: no timing requirement
set_false_path -from [get_ports { btn_i[*] sw_i[*] }]
set_false_path -to   [get_ports { led_o[*] buzzer_sig_o }]
