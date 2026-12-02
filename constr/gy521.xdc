## ============================================================================
## gy521.xdc - GY-521 (MPU-6050 accelerometer, I2C 0x68) on the Arduino header
## Owner : integrator (only the integrator edits constraint files)
## Source: docs/PIN_MAP.md and hw_tests/gy521_mpu6050/constr/gy521_test.xdc
##         (verified on the board 2026-11-30). Replaces acl2.xdc (Pmod ACL2).
##         GY-521 VCC -> 3.3 V (never 5 V), GND -> GND, XDA/XCL/AD0/INT open.
## Note  : the course XDC lists ar_scl = P16 / ar_sda = P15; on this board the
##         working order is SCL = P15, SDA = P16 (verified with the OLED and
##         GY-521 tests).
## ============================================================================

## Open drain (RTL drives only 0 or Z). Internal pull-ups as a backup; the
## GY-521 has its own 2.2 kOhm pull-ups to its on-board 3.3 V regulator.
## Arduino header SCL -> GY-521 SCL
set_property -dict { PACKAGE_PIN P15 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { gy_scl_io }]
## Arduino header SDA -> GY-521 SDA
set_property -dict { PACKAGE_PIN P16 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { gy_sda_io }]

## I2C runs at about 100 kHz and both lines go through synchronizers, so the
## pins are not timed against the 125 MHz clock.
set_false_path -to   [get_ports { gy_scl_io gy_sda_io }]
set_false_path -from [get_ports { gy_scl_io gy_sda_io }]
