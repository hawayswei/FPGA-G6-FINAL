# ============================================================================
# build.tcl - full build of guardian_top (bitstream + ILA probes file)
#
# Usage (Windows command prompt, from the repo root):
#     D:\Xilinx\Vivado\2019.2\bin\vivado.bat -mode batch -source scripts/build.tcl
#
# Non-project mode: reads rtl/, ip/, constr/ straight from the repo and writes
#     build/guardian/guardian_top.bit   bitstream
#     build/guardian/guardian_top.ltx   ILA probes (needed by capture.tcl)
#     build/guardian/timing.rpt, utilization.rpt, build_result.txt
# Does not touch vivado_prj. The ILA .xci is copied into build/guardian/ip
# so its generated files do not land in ip/ (and paths stay short).
# ============================================================================

set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file dirname $script_dir]
source [file join $script_dir common.tcl]

set out_dir     [file join $repo_root build guardian]
set result_file [file join $out_dir build_result.txt]
file mkdir $out_dir

proc write_result {path text} {
    set fh [open $path w]
    puts $fh $text
    close $fh
}

write_result $result_file "RUNNING"

if {[catch {
    assert_safe_path $repo_root
    set_part $FPGA_PART

    read_verilog [glob_recursive [file join $repo_root rtl] *.v]

    set ip_dir [file join $out_dir ip]
    file delete -force $ip_dir
    file mkdir $ip_dir
    foreach x [glob_recursive [file join $repo_root ip] *.xci] {
        set name [file rootname [file tail $x]]
        file mkdir [file join $ip_dir $name]
        file copy -force $x [file join $ip_dir $name]
        read_ip [file join $ip_dir $name [file tail $x]]
    }
    if {[llength [get_ips -quiet]] > 0} {
        generate_target all [get_ips]
        synth_ip [get_ips]
    }

    foreach x [glob -nocomplain -directory [file join $repo_root constr] *.xdc] { read_xdc $x }

    synth_design -top $TOP_MODULE -part $FPGA_PART
    opt_design
    place_design
    route_design
    report_timing_summary -file [file join $out_dir timing.rpt]
    report_utilization    -file [file join $out_dir utilization.rpt]
    write_bitstream    -force [file join $out_dir ${TOP_MODULE}.bit]
    write_debug_probes -force [file join $out_dir ${TOP_MODULE}.ltx]
    set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
} err]} {
    puts "BUILD FAILED: $err"
    write_result $result_file "FAIL: $err"
    exit 1
}

if {$wns < 0} {
    puts "BUILD FAILED: timing not met, WNS = $wns ns (see build/guardian/timing.rpt)"
    write_result $result_file "FAIL: timing WNS=$wns"
    exit 1
}
puts "BUILD PASSED: WNS = $wns ns"
write_result $result_file "PASS WNS=$wns"
exit 0
