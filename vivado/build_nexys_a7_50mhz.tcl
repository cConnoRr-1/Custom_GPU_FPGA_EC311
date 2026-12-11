# First-render target using a real 50 MHz PLL clock on the Nexys A7.
set nexys_core_mhz 50
source [file join [file dirname [file normalize [info script]]] build_nexys_a7.tcl]
