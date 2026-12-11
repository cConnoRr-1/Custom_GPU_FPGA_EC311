# Save this script next to gpu_serial.tcl. In Vivado's Tcl Console run:
# source gpu_spin.tcl
# gpu_spin_cube COM5
source [file join [file dirname [file normalize [info script]]] gpu_serial.tcl]

namespace eval ::gpu_spin {
    # Cube shader with signed Q16.16 yaw sine in r27 and cos(yaw)-1 in r28.
    variable shader {
        0x18c00001 0x04c6e000 0x10e13000 0x1103d800 0x04e74000 0x11233000
        0x1141d800 0x09295000 0x1ca0578f 0x1cc0f090 0x11023000 0x11492800
        0x09085000 0x11622800 0x11293000 0x05295800 0x19800004 0x05296000
        0x0529d000 0x04e7c000 0x0508c800 0x29a90000 0x10e76800 0x11086800
        0x19800068 0x10e76000 0x11086000 0x19800050 0x068c3800 0x1980003c
        0x0aac4000 0x38000000 0xfc000000
    }
}

proc ::gpu_spin::animate {channel vertices frames} {
    variable shader

    ::gpu_serial::wait_idle $channel
    set address 0
    foreach word $shader {
        ::gpu_serial::exchange $channel $address $word
        incr address
    }
    set address 0x400
    foreach word [lrange $vertices 0 143] {
        ::gpu_serial::exchange $channel $address $word
        incr address
    }
    for {set address 0x800} {$address <= 0x802} {incr address} {
        ::gpu_serial::exchange $channel $address 0
    }
    ::gpu_serial::exchange $channel 0xf00 36
    ::gpu_serial::exchange $channel 0xf02 0x0843

    set radians_per_frame [expr {2.0 * acos(-1.0) / 60.0}]
    for {set frame 0} {$frame <= $frames} {incr frame} {
        set angle [expr {$frame * $radians_per_frame}]
        ::gpu_serial::exchange $channel 0x803 [expr {round(65536.0 * sin($angle))}]
        ::gpu_serial::exchange $channel 0x804 [expr {round(65536.0 * cos($angle)) - 65536}]
        ::gpu_serial::exchange $channel 0xf01 1
        if {[::gpu_serial::wait_idle $channel] & 2} {
            error "GPU reported a draw fault at animation frame $frame."
        }
        if {$frame < $frames} {after 30}
    }
    puts "Cube animation complete."
}

proc gpu_spin_cube {port {frames 60}} {
    if {![regexp -nocase {^COM[1-9][0-9]*$} $port]} {
        error "Use the Windows COM port name, for example COM5."
    }
    if {![string is integer -strict $frames] || $frames < 1 || $frames > 600} {
        error "Frame count must be between 1 and 600."
    }
    set vertices [::gpu_serial::read_hex_words cube_vertices.hex 1024]
    set channel [open [format {//./%s} $port] r+]
    set code [catch {
        fconfigure $channel -mode 115200,n,8,1 -handshake none \
            -translation binary -buffering none -blocking 0
        ::gpu_spin::animate $channel $vertices $frames
    } result options]
    catch {close $channel}
    if {$code} {
        return -options $options $result
    }
}
