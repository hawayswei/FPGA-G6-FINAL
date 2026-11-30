# Non-project build of the GY-521 (MPU-6050) compatibility test.
# Usage (from the repo root):
#   D:/Xilinx/Vivado/2019.2/bin/vivado.bat -mode batch -source hw_tests/gy521_mpu6050/build.tcl
# Output: build/gy521_test/gy521_test.bit (build/ is git-ignored)

set here     [file dirname [file normalize [info script]]]
set repo     [file normalize [file join $here .. ..]]
set out_dir  [file join $repo build gy521_test]
file mkdir $out_dir

read_verilog [file join $here rtl gy521_i2c_master.v]
read_verilog [file join $here rtl gy521_accel_reader.v]
read_verilog [file join $here rtl gy521_test_top.v]
read_verilog [file join $repo hw_tests lcd1602 rtl lcd1602_driver.v]
read_xdc     [file join $here constr gy521_test.xdc]

synth_design -top gy521_test_top -part xc7z020clg400-1
opt_design
place_design
route_design

report_timing_summary -file [file join $out_dir timing_summary.rpt]
report_utilization    -file [file join $out_dir utilization.rpt]
report_io             -file [file join $out_dir io.rpt]

write_bitstream -force [file join $out_dir gy521_test.bit]

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set cw  [get_msg_config -count -severity {CRITICAL WARNING}]
set fh [open [file join $out_dir build_result.txt] w]
puts $fh "WNS=$wns"
puts $fh "CRITICAL_WARNINGS=$cw"
close $fh
puts "INFO: build finished, WNS=$wns, critical warnings=$cw"
