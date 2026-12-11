# Save next to gpu_spin.tcl and gpu_serial.tcl.
# Run from Vivado's Tcl Console: source gpu_scene.tcl
# Then run: gpu_scene COM5
source [file join [file dirname [file normalize [info script]]] gpu_spin.tcl]

proc ::gpu_spin::scene_vertices {} {
    set source [::gpu_serial::read_hex_words cube_vertices.hex 1024]
    # Signed Q16.16 center XYZ, half extent, and RGB565 face colors.
    set boxes {
        {-81920     0 -40960 40960 {0x4f3d 0x2bd5 0x3e9c 0x35da 0x8f7f 0x2c15}}
        {  8192 24576  57344 45056 {0xfcc8 0xb2c5 0xfda9 0xe3a6 0xfed2 0x9a64}}
        { 90112 -16384 -24576 36864 {0xfab0 0xa192 0xec35 0xd278 0xfd97 0x99d1}}
    }
    set vertices {}
    foreach box $boxes {
        lassign $box x y z radius palette
        for {set index 0} {$index < 36} {incr index} {
            set base [expr {$index * 4}]
            foreach center [list $x $y $z] axis {0 1 2} {
                set coordinate [expr {[lindex $source [expr {$base + $axis}]] & 0xffffffff}]
                if {$coordinate >= 0x80000000} {incr coordinate -4294967296}
                lappend vertices [expr {$center + (($coordinate * $radius) >> 16)}]
            }
            lappend vertices [lindex $palette [expr {$index / 6}]]
        }
    }
    return $vertices
}

proc ::gpu_spin::orbit_scene {channel vertices frames} {
    variable shader
    set vertex_count [expr {[llength $vertices] / 4}]
    ::gpu_serial::wait_idle $channel
    set address 0
    foreach word $shader {
        ::gpu_serial::exchange $channel $address $word
        incr address
    }
    set address 0x400
    foreach word $vertices {
        ::gpu_serial::exchange $channel $address $word
        incr address
    }
    for {set address 0x800} {$address <= 0x802} {incr address} {
        ::gpu_serial::exchange $channel $address 0
    }
    ::gpu_serial::exchange $channel 0xf00 $vertex_count
    ::gpu_serial::exchange $channel 0xf02 0x0843

    set turn [expr {2.0 * acos(-1.0)}]
    set start [clock clicks -milliseconds]
    for {set frame 0} {$frame < $frames} {incr frame} {
        set angle [expr {$turn * (1.0/12 + double($frame)/$frames)}]
        ::gpu_serial::exchange $channel 0x803 [expr {round(65536.0 * sin($angle))}]
        ::gpu_serial::exchange $channel 0x804 [expr {round(65536.0 * cos($angle)) - 65536}]
        ::gpu_serial::exchange $channel 0xf01 1
        if {[::gpu_serial::wait_idle $channel] & 2} {
            error "GPU reported a draw fault at scene frame [expr {$frame + 1}]."
        }
    }
    set elapsed [expr {max(1, [clock clicks -milliseconds] - $start)}]
    puts [format "%d frames, %d triangles submitted per frame, %.1f frames/s including UART and VGA sync." \
        $frames [expr {$vertex_count / 3}] [expr {1000.0 * $frames / $elapsed}]]
}

proc gpu_scene {port {frames 60}} {
    if {![regexp -nocase {^COM[1-9][0-9]*$} $port]} {
        error "Use the Windows COM port name, for example COM5."
    }
    if {![string is integer -strict $frames] || $frames < 1 || $frames > 360} {
        error "Frame count must be between 1 and 360."
    }
    set vertices [::gpu_spin::scene_vertices]
    set channel [open [format {//./%s} $port] r+]
    set code [catch {
        fconfigure $channel -mode 115200,n,8,1 -handshake none \
            -translation binary -buffering none -blocking 0
        ::gpu_spin::orbit_scene $channel $vertices $frames
    } result options]
    catch {close $channel}
    if {$code} {
        return -options $options $result
    }
}
