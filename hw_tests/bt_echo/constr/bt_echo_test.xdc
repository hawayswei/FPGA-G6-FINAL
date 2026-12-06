## bt_echo_test - Bluetooth module check on both Pmod A rows (9600 8N1)
set_property -dict { PACKAGE_PIN H16 IOSTANDARD LVCMOS33 } [get_ports { clk_i }]
create_clock -add -name sys_clk_pin -period 8.000 [get_ports { clk_i }]

set_property -dict { PACKAGE_PIN D19 IOSTANDARD LVCMOS33 } [get_ports { btn_i[0] }]
set_property -dict { PACKAGE_PIN D20 IOSTANDARD LVCMOS33 } [get_ports { btn_i[1] }]
set_property -dict { PACKAGE_PIN L20 IOSTANDARD LVCMOS33 } [get_ports { btn_i[2] }]
set_property -dict { PACKAGE_PIN L19 IOSTANDARD LVCMOS33 } [get_ports { btn_i[3] }]

set_property -dict { PACKAGE_PIN R14 IOSTANDARD LVCMOS33 } [get_ports { led_o[0] }]
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports { led_o[1] }]
set_property -dict { PACKAGE_PIN N16 IOSTANDARD LVCMOS33 } [get_ports { led_o[2] }]
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports { led_o[3] }]

## Pmod A bottom row: pin 9 = W18 (FPGA TX), pin 10 = W19 (FPGA RX)
set_property -dict { PACKAGE_PIN W18 IOSTANDARD LVCMOS33 } [get_ports { bot_tx_o }]
set_property -dict { PACKAGE_PIN W19 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { bot_rx_i }]
## Pmod A top row: pin 3 = Y16 (FPGA TX), pin 4 = Y17 (FPGA RX), as in Lab 4
set_property -dict { PACKAGE_PIN Y16 IOSTANDARD LVCMOS33 } [get_ports { top_tx_o }]
set_property -dict { PACKAGE_PIN Y17 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { top_rx_i }]

set_false_path -to   [get_ports { led_o[*] bot_tx_o top_tx_o }]
set_false_path -from [get_ports { btn_i[*] bot_rx_i top_rx_i }]
