# 320x240 Doom on the shared triangle rasterizer on the Nexys A7-100T.
set script_dir [file dirname [file normalize [info script]]]
if {![info exists doom_uart_baud]} { set doom_uart_baud 6000000 }
switch -- $doom_uart_baud {
    6000000 { set doom_uart_div 17 }
    2000000 { set doom_uart_div 50 }
    default { error "doom_uart_baud must be 6000000 or 2000000" }
}
set argv [list xc7a100tcsg324-1 bit [file join $script_dir nexys-a7.xdc] 100 4 $doom_uart_div gpu_nexys_a7 1 1 1]
set argc [llength $argv]
source [file join $script_dir build.tcl]
