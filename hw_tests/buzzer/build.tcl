# Non-project build of the buzzer module test.
# Usage (from the repo root):
#   D:/Xilinx/Vivado/2019.2/bin/vivado.bat -mode batch -source hw_tests/buzzer/build.tcl
# Output: build/buzzer_test/buzzer_test.bit (build/ is git-ignored)

set here     [file dirname [file normalize [info script]]]
set repo     [file normalize [file join $here .. ..]]
set out_dir  [file join $repo build buzzer_test]
file mkdir $out_dir

read_verilog [file join $here rtl buzzer_test_top.v]
read_xdc     [file join $here constr buzzer_test.xdc]

# SIG polarity: set environment variable SIG_ACTIVE_LOW=1 before running for a
# "low-level trigger" module. Default 0 = beep when SIG is high.
set pol 0
if {[info exists ::env(SIG_ACTIVE_LOW)]} { set pol $::env(SIG_ACTIVE_LOW) }
puts "INFO: SIG_ACTIVE_LOW=$pol"

synth_design -top buzzer_test_top -part xc7z020clg400-1 -generic SIG_ACTIVE_LOW=$pol
opt_design
place_design
route_design

report_timing_summary -file [file join $out_dir timing_summary.rpt]
report_utilization    -file [file join $out_dir utilization.rpt]
report_io             -file [file join $out_dir io.rpt]

write_bitstream -force [file join $out_dir buzzer_test.bit]

set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set fh [open [file join $out_dir build_result.txt] w]
puts $fh "WNS=$wns"
puts $fh "SIG_ACTIVE_LOW=$pol"
close $fh
puts "INFO: build finished, WNS=$wns"
set fh [open [file join $out_dir build_result.txt] a]
puts $fh "CRITICAL_WARNINGS=[get_msg_config -count -severity {CRITICAL WARNING}]"
close $fh
