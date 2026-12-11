# Run from any directory using Vivado batch mode. Paths passed on the command
# line are resolved against the caller's working directory before changing it.
if {$argc < 2 || $argc > 10} {
    error "usage: build.tcl PART synth|bit ?BOARD_XDC or -? ?CLOCK_MHZ? ?PIXEL_DIV? ?CLKS_PER_BIT? ?TOP? ?RENDER_SCALE? ?DOOM_ENABLE? ?DOOM_TRIANGLES?"
}
lassign $argv part stage pins mhz pixel_div uart_div top render_scale doom_enable doom_triangles
if {$doom_triangles eq ""} { set doom_triangles 0 }
if {$doom_triangles ni {0 1}} { error "DOOM_TRIANGLES must be 0 or 1" }
if {$doom_enable eq ""} { set doom_enable 0 }
if {$doom_enable ni {0 1}} { error "DOOM_ENABLE must be 0 or 1" }
if {$doom_triangles && !$doom_enable} { error "DOOM_TRIANGLES requires DOOM_ENABLE" }
if {$doom_enable && ($top ne "gpu_nexys_a7" || $mhz != 100 || $uart_div ni {17 50})} {
    error "Doom builds require the 100 MHz Nexys A7 wrapper and a UART divider of 17 or 50."
}
if {$top eq ""} { set top gpu_board }
if {$top ni {gpu_board gpu_nexys_a7 gpu_nexys_a7_50mhz}} { error "unsupported board wrapper: $top" }
if {$render_scale eq ""} { set render_scale 0 }
if {$render_scale ni {0 1}} { error "render scale must be 0 (160x120) or 1 (320x240)" }
if {$mhz eq ""} { set mhz 100.0 }
if {$pixel_div eq ""} { set pixel_div 4 }
if {$uart_div eq ""} { set uart_div 868 }
if {![string is double -strict $mhz] || $mhz <= 0 ||
    ![string is integer -strict $pixel_div] || $pixel_div < 2 ||
    ![string is integer -strict $uart_div] || $uart_div < 8} {
    error "invalid clock or divider settings"
}
if {$stage ni {synth bit}} { error "stage must be synth or bit" }
if {$pins ne "" && $pins ne "-"} {
    set pins [file normalize $pins]
    if {![file isfile $pins]} { error "board XDC does not exist: $pins" }
}
if {$stage eq "bit" && ($pins eq "" || $pins eq "-")} {
    error "bitstream generation requires an XDC for the exact board"
}

set root [file normalize [file join [file dirname [info script]] ..]]
cd $root
set build_dir [expr {$top eq "gpu_nexys_a7_50mhz" ? "vivado_50mhz" : "vivado"}]
if {$render_scale == 1} { append build_dir _320x240 }
if {$doom_enable} { append build_dir _doom }
if {$doom_triangles} { append build_dir _triangles }
set out [file join $root build $build_dir]
file mkdir $out
set_param general.maxThreads 4
read_verilog [lsort [glob rtl/*.v]]

# Read the clock constraint into synthesis separately from physical pinout.
set clock_xdc [file join $out clock.xdc]
set clock_file [open $clock_xdc w]
puts $clock_file [format {create_clock -name core_clk -period %.6f [get_ports clk]} [expr {1000.0/$mhz}]]
close $clock_file
read_xdc $clock_xdc
if {$pins ne "" && $pins ne "-"} { read_xdc $pins }

set generics [list PIXEL_DIV=$pixel_div CLKS_PER_BIT=$uart_div]
if {$top ne "gpu_nexys_a7_50mhz"} {
    lappend generics CLOCK_HZ=[expr {round(1000000.0 * $mhz)}]
}
if {$render_scale == 1} { lappend generics RENDER_SCALE=1 }
if {$doom_enable} { lappend generics DOOM_ENABLE=1 }
if {$doom_triangles} { lappend generics DOOM_TRIANGLES=1 }
synth_design -top $top -part $part -generic $generics
write_checkpoint -force [file join $out synthesized.dcp]
report_utilization -file [file join $out synth_utilization.rpt]
report_timing_summary -file [file join $out synth_timing.rpt]

if {$stage eq "bit"} {
    opt_design
    place_design
    route_design
    report_clocks -file [file join $out routed_clocks.rpt]
    if {$top eq "gpu_nexys_a7_50mhz"} {
        set pll_clock [get_clocks -of_objects [get_pins core_pll/CLKOUT0]]
        if {[llength $pll_clock] != 1 || abs([get_property PERIOD $pll_clock] - 20.0) > 0.001} {
            error "expected a 20 ns PLL output clock; inspect [file join $out routed_clocks.rpt]"
        }
    }
    write_checkpoint -force [file join $out routed.dcp]
    report_utilization -file [file join $out routed_utilization.rpt]
    report_timing_summary -report_unconstrained -file [file join $out routed_timing.rpt]
    report_drc -file [file join $out routed_drc.rpt]
    foreach {analysis delay} {setup max hold min} {
        set worst [get_timing_paths -delay_type $delay -max_paths 1 -nworst 1]
        if {[llength $worst] != 1} {
            error "no constrained $analysis path found; inspect [file join $out routed_timing.rpt]"
        }
        set slack [get_property SLACK $worst]
        if {$slack < 0} {
            puts "Routed $analysis slack: $slack ns"
            report_timing -delay_type min_max -max_paths 3 -file [file join $out routed_paths.rpt]
            error "routed timing check failed; inspect [file join $out routed_paths.rpt]"
        }
    }
    write_bitstream -force [file join $out "${top}.bit"]
}
