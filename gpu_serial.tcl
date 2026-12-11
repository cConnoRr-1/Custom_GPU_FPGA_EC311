# Copy this file next to the demo/ folder in the artix7-gpu project.
# In Vivado's Tcl Console: source gpu_serial.tcl
# Then run: gpu_render_cube COM5
namespace eval ::gpu_serial {
    variable project_dir [file dirname [file normalize [info script]]]
}

proc ::gpu_serial::exchange {channel address {value {}}} {
    set header [expr {$address >> 8}]
    if {$value eq ""} {
        set value 0
    } else {
        set header [expr {$header | 0x80}]
    }

    set packet [binary format ccci 0xa5 [expr {$address & 0xff}] $header $value]
    puts -nonewline $channel $packet
    flush $channel

    set reply ""
    set deadline [expr {[clock clicks -milliseconds] + 1500}]
    while {[string length $reply] < 5} {
        append reply [read $channel [expr {5 - [string length $reply]}]]
        if {[string length $reply] == 5} {
            break
        }
        if {[eof $channel] || [clock clicks -milliseconds] >= $deadline} {
            error [format "No complete GPU reply for address 0x%03X. Check the COM port and loaded bitstream." $address]
        }
        after 2
    }

    binary scan $reply cuiu tag data
    if {$tag != 0x5a} {
        error [format "GPU rejected address 0x%03X (reply 0x%02X)." $address $tag]
    }
    return $data
}

proc ::gpu_serial::wait_idle {channel} {
    set deadline [expr {[clock clicks -milliseconds] + 10000}]
    while {[clock clicks -milliseconds] < $deadline} {
        set status [exchange $channel 0xf03]
        if {!($status & 1)} {
            return $status
        }
        after 20
    }
    error "GPU remained busy for 10 seconds."
}

proc ::gpu_serial::read_hex_words {name expected_count} {
    variable project_dir
    set filename [file join $project_dir demo $name]
    set channel [open $filename r]
    set code [catch {read $channel} content options]
    close $channel
    if {$code} {
        return -options $options $content
    }
    set result {}
    foreach token [regexp -all -inline {\S+} $content] {
        if {![regexp {^[0-9a-fA-F]{1,8}$} $token]} {
            error "Invalid hex word '$token' in $filename."
        }
        lappend result [scan $token %x]
    }
    if {[llength $result] != $expected_count} {
        error "Expected $expected_count hex words in $filename."
    }
    return $result
}

proc ::gpu_serial::upload_cube {channel program vertices offset} {
    wait_idle $channel
    set address 0
    foreach word $program {
        exchange $channel $address $word
        incr address
    }
    set address 0x400
    foreach word [lrange $vertices 0 143] {
        exchange $channel $address $word
        incr address
    }

    exchange $channel 0x800 $offset
    for {set address 0x801} {$address <= 0x807} {incr address} {
        exchange $channel $address 0
    }
    exchange $channel 0xf00 36
    exchange $channel 0xf02 0x0843
    exchange $channel 0xf01 1
    if {[wait_idle $channel] & 2} {
        error "GPU reported a draw fault."
    }
    puts "GPU render complete (36 vertices, 12 submitted triangles)."
}

proc gpu_render_cube {port {x_offset 0x8000}} {
    if {![regexp -nocase {^COM[1-9][0-9]*$} $port]} {
        error "Use the Windows COM port name, for example COM5."
    }
    if {![string is wideinteger -strict $x_offset] || $x_offset < -2147483648 || $x_offset > 4294967295} {
        error "The X offset must fit in a signed or unsigned 32-bit Q16.16 word."
    }
    set program [::gpu_serial::read_hex_words cube_shader.hex 256]
    set vertices [::gpu_serial::read_hex_words cube_vertices.hex 1024]

    set channel [open [format {//./%s} $port] r+]
    set code [catch {
        fconfigure $channel -mode 115200,n,8,1 -handshake none \
            -translation binary -buffering none -blocking 0
        ::gpu_serial::upload_cube $channel $program $vertices $x_offset
    } result options]
    catch {close $channel}
    if {$code} {
        return -options $options $result
    }
}
