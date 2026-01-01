set part xc7z020clg400-1
set period 10.0
set here [file dirname [file normalize [info script]]]
set rtl [file join $here .. rtl]
set out [file join $here reports]

set_param general.maxThreads 1
file mkdir $out

foreach f {sample_sync sample_fifo cordic seq_mul seq_div channelizer solver strum_core} {
  read_verilog [list [file join $rtl $f.v]]
}
set_property include_dirs [list $rtl] [current_fileset]

synth_design -top strum_core -part $part -mode out_of_context -include_dirs [list $rtl]
create_clock -name clk -period $period [get_ports clk]
opt_design
place_design
route_design

report_utilization -file [file join $out utilization.txt]
report_utilization -hierarchical -file [file join $out utilization_by_block.txt]
report_timing_summary -max_paths 5 -file [file join $out timing.txt]
report_power -file [file join $out power.txt]
set worst [open [file join $out worst_paths.txt] w]
foreach path [get_timing_paths -setup -max_paths 40 -nworst 1 -unique_pins] {
  puts $worst [format "%8.3f  %2d  %s -> %s" [get_property SLACK $path] [get_property LOGIC_LEVELS $path] [get_property STARTPOINT_PIN $path] [get_property ENDPOINT_PIN $path]]
}
close $worst