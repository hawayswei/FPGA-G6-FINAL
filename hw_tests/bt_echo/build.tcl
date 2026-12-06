# Non-project build of the Bluetooth echo test (both Pmod A rows).
# Usage (from the repo root):
#   D:/Xilinx/Vivado/2019.2/bin/vivado.bat -mode batch -source hw_tests/bt_echo/build.tcl
# Output: build/bt_echo_test/bt_echo_test.bit (build/ is git-ignored)

set here    [file dirname [file normalize [info script]]]
set repo    [file normalize [file join $here .. ..]]
set out_dir [file join $repo build bt_echo_test]
file mkdir $out_dir

read_verilog [glob [file join $here rtl *.v]]
read_verilog [file join $repo rtl bluetooth bt_uart_rx.v]
read_verilog [file join $repo rtl bluetooth bt_uart_tx.v]
read_xdc     [file join $here constr bt_echo_test.xdc]

synth_design -top bt_echo_test_top -part xc7z020clg400-1
opt_design
place_design
route_design
report_io -file [file join $out_dir io.rpt]
write_bitstream -force [file join $out_dir bt_echo_test.bit]

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set fh [open [file join $out_dir build_result.txt] w]
puts $fh "WNS=$wns"
puts $fh "CRITICAL_WARNINGS=[get_msg_config -count -severity {CRITICAL WARNING}]"
close $fh
