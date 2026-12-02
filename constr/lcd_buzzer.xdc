## ============================================================================
## lcd_buzzer.xdc - 1602A LCD and Grove buzzer on the Arduino header
## Owner : integrator (only the integrator edits constraint files)
## Source: docs/PIN_MAP.md; same pins as hw_tests/lcd1602 and hw_tests/buzzer
##         (both verified on the board).
##         LCD: VDD and backlight A on 5 V, RW to GND, V0 through 5.6 kOhm to
##         GND. The FPGA only drives the LCD inputs (3.3 V is a valid high).
##         Buzzer: Seeed Grove Buzzer v1.3 (GND VCC NC SIG), VCC on 3.3 V.
## ============================================================================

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

## AR4 -> buzzer SIG
set_property -dict { PACKAGE_PIN V15 IOSTANDARD LVCMOS33 DRIVE 8 SLEW SLOW } [get_ports { buzzer_sig_o }]

## Slow outputs (microsecond LCD phases, audible buzzer): no timing requirement
set_false_path -to [get_ports { lcd_rs_o lcd_e_o lcd_d_o[*] buzzer_sig_o }]
