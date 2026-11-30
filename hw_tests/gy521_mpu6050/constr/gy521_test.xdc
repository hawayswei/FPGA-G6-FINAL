## GY-521 (MPU-6050) compatibility test on PYNQ-Z2 (xc7z020clg400-1)
## GY-521 is wired to the Arduino header I2C pins (silkscreen SCL / SDA, next
## to AREF), the same bus the OLED test uses (OLED 0x3C, MPU-6050 0x68).
## Pmod A/B (main project) are not used. Optional 1602A LCD on AR8..AR13.
## Not read by scripts/check.tcl. Pins follow docs/PIN_MAP.md.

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

## RGB LEDs (status, dominant axis)
set_property -dict { PACKAGE_PIN N15 IOSTANDARD LVCMOS33 } [get_ports { led4_r_o }]
set_property -dict { PACKAGE_PIN G17 IOSTANDARD LVCMOS33 } [get_ports { led4_g_o }]
set_property -dict { PACKAGE_PIN L15 IOSTANDARD LVCMOS33 } [get_ports { led4_b_o }]
set_property -dict { PACKAGE_PIN M15 IOSTANDARD LVCMOS33 } [get_ports { led5_r_o }]
set_property -dict { PACKAGE_PIN L14 IOSTANDARD LVCMOS33 } [get_ports { led5_g_o }]
set_property -dict { PACKAGE_PIN G14 IOSTANDARD LVCMOS33 } [get_ports { led5_b_o }]

## GY-521 I2C, open-drain (RTL drives only 0 or Z). Internal pull-ups as a
## backup; the GY-521 has its own pull-ups to its on-board 3.3 V regulator.
## SCL = P15 / SDA = P16 was verified on the board by the OLED test
## (the course XDC lists them the other way round).
## Arduino header SCL -> GY-521 SCL
set_property -dict { PACKAGE_PIN P15 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { gy_scl_io }]
## Arduino header SDA -> GY-521 SDA
set_property -dict { PACKAGE_PIN P16 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { gy_sda_io }]

## Optional LCD (write-only, 4-bit mode), same wiring as hw_tests/lcd1602.
## AR8  -> LCD pin 4  RS
set_property -dict { PACKAGE_PIN V17 IOSTANDARD LVCMOS33 } [get_ports { lcd_rs_o }]
## AR9  -> LCD pin 6  E
set_property -dict { PACKAGE_PIN V18 IOSTANDARD LVCMOS33 } [get_ports { lcd_e_o }]
## AR10 -> LCD pin 11 D4
set_property -dict { PACKAGE_PIN T16 IOSTANDARD LVCMOS33 } [get_ports { lcd_d_o[0] }]
## AR11 -> LCD pin 12 D5
set_property -dict { PACKAGE_PIN R17 IOSTANDARD LVCMOS33 } [get_ports { lcd_d_o[1] }]
## AR12 -> LCD pin 13 D6
set_property -dict { PACKAGE_PIN P18 IOSTANDARD LVCMOS33 } [get_ports { lcd_d_o[2] }]
## AR13 -> LCD pin 14 D7
set_property -dict { PACKAGE_PIN N17 IOSTANDARD LVCMOS33 } [get_ports { lcd_d_o[3] }]

## Slow asynchronous I/O: no timing requirement
set_false_path -from [get_ports { btn_i[*] sw_i[*] gy_scl_io gy_sda_io }]
set_false_path -to   [get_ports { led_o[*] led4_*_o led5_*_o gy_scl_io gy_sda_io lcd_rs_o lcd_e_o lcd_d_o[*] }]
