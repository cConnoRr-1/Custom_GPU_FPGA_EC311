# Run in an empty Vivado session or in batch mode. Override nexys_variant
# before sourcing this file for a Nexys A7-50T.
if {![info exists nexys_variant]} { set nexys_variant 100 }
if {$nexys_variant ni {50 100}} { error "nexys_variant must be 50 or 100" }
if {![info exists nexys_core_mhz]} { set nexys_core_mhz 100 }
if {![info exists nexys_render_scale]} { set nexys_render_scale 0 }
if {$nexys_render_scale eq "1" && $nexys_variant eq "50"} {
    error "The 320x240 framebuffer exceeds the Nexys A7-50T block RAM capacity."
}
set script_dir [file dirname [file normalize [info script]]]
switch -- $nexys_core_mhz {
    100 { set wrapper {4 868 gpu_nexys_a7} }
    50 { set wrapper {2 434 gpu_nexys_a7_50mhz} }
    default { error "nexys_core_mhz must be 50 or 100" }
}
set argv [list xc7a${nexys_variant}tcsg324-1 bit [file join $script_dir nexys-a7.xdc] \
               100 {*}$wrapper $nexys_render_scale]
set argc [llength $argv]
source [file join $script_dir build.tcl]
