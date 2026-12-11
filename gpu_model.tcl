# Copy this script and scout.obj beside gpu_scene.tcl in the GPU project.
source [file join [file dirname [file normalize [info script]]] gpu_scene.tcl]

namespace eval ::gpu_obj {
    variable directory [file dirname [file normalize [info script]]]
    variable palette {
        hull {83 168 209}
        spine {117 204 230}
        wing {53 128 161}
        mark {228 241 247}
        canopy {248 186 82}
        engine {91 245 224}
        default {114 183 224}
    }
}

proc ::gpu_obj::read_mesh {channel} {
    set points {}
    set triangles {}
    set material default
    set line_number 0
    while {[gets $channel line] >= 0} {
        incr line_number
        set words [regexp -all -inline {\S+} [lindex [split $line #] 0]]
        if {[llength $words] == 0} {continue}
        switch -- [lindex $words 0] {
            v {
                if {[llength $words] < 4} {error "OBJ line $line_number needs XYZ coordinates."}
                set point {}
                foreach token [lrange $words 1 3] {
                    if {[catch {expr {abs(double($token)) <= 1.0e9}} valid] || !$valid} {
                        error "Invalid OBJ coordinate on line $line_number."
                    }
                    lappend point [expr {double($token)}]
                }
                lappend points $point
            }
            usemtl {set material [lindex $words 1]}
            f {
                if {[llength $words] != 4} {
                    error "OBJ line $line_number is not a triangle. Triangulate the model before exporting."
                }
                if {[llength $triangles] == 85} {error "This GPU accepts at most 85 triangles per draw."}
                set triangle [list $material]
                set count [llength $points]
                foreach token [lrange $words 1 3] {
                    set index [lindex [split $token /] 0]
                    if {![regexp {^-?[1-9][0-9]*$} $index]} {
                        error "Invalid OBJ vertex index on line $line_number."
                    }
                    set index [expr {$index < 0 ? $count + $index : $index - 1}]
                    if {$index < 0 || $index >= $count} {
                        error "OBJ vertex index is out of range on line $line_number."
                    }
                    lappend triangle [lindex $points $index]
                }
                lappend triangles $triangle
            }
        }
    }
    if {[llength $triangles] == 0} {error "The OBJ file has no triangles."}
    return $triangles
}

proc ::gpu_obj::shade {material a b c} {
    variable palette
    lassign $a ax ay az
    lassign $b bx by bz
    lassign $c cx cy cz
    set nx [expr {($by-$ay)*($cz-$az) - ($bz-$az)*($cy-$ay)}]
    set ny [expr {($bz-$az)*($cx-$ax) - ($bx-$ax)*($cz-$az)}]
    set nz [expr {($bx-$ax)*($cy-$ay) - ($by-$ay)*($cx-$ax)}]
    set length [expr {sqrt($nx*$nx+$ny*$ny+$nz*$nz)}]
    if {$length == 0} {error "The OBJ file contains a zero-area triangle."}
    set diffuse [expr {max(0.0, (-0.25*$nx-0.72*$ny-0.64*$nz)/$length)}]
    set brightness [expr {$material eq "engine" ? 1.0 : 0.47+0.53*$diffuse}]
    if {![dict exists $palette $material]} {set material default}
    lassign [dict get $palette $material] r g b
    return [expr {(round($r*$brightness) >> 3) << 11 |
                  (round($g*$brightness) >> 2) << 5  |
                  (round($b*$brightness) >> 3)}]
}

proc ::gpu_obj::vertex_words {filename} {
    set channel [open $filename r]
    set code [catch {read_mesh $channel} triangles options]
    close $channel
    if {$code} {return -options $options $triangles}

    set low {1.0e9 1.0e9 1.0e9}
    set high {-1.0e9 -1.0e9 -1.0e9}
    foreach triangle $triangles {
        foreach point [lrange $triangle 1 3] {
            for {set axis 0} {$axis < 3} {incr axis} {
                set value [lindex $point $axis]
                lset low $axis [expr {min($value, [lindex $low $axis])}]
                lset high $axis [expr {max($value, [lindex $high $axis])}]
            }
        }
    }
    set middle {}
    set span 0.0
    foreach lo $low hi $high {
        lappend middle [expr {($lo + $hi)*0.5}]
        set span [expr {max($span, $hi - $lo)}]
    }
    if {$span == 0} {error "The OBJ model has zero size."}
    set scale [expr {2.8*65536.0/$span}]
    set result {}
    foreach triangle $triangles {
        set color [shade {*}$triangle]
        foreach point [lrange $triangle 1 3] {
            foreach coordinate $point center $middle {
                lappend result [expr {round(($coordinate-$center)*$scale)}]
            }
            lappend result $color
        }
    }
    return $result
}

proc gpu_render_obj {port {filename ""} {frames 60}} {
    if {![regexp -nocase {^COM[1-9][0-9]*$} $port]} {error "Use a Windows COM port name such as COM5."}
    if {![string is integer -strict $frames] || $frames < 1 || $frames > 360} {
        error "Frame count must be between 1 and 360."
    }
    if {$filename eq ""} {set filename [file join $::gpu_obj::directory scout.obj]}
    set vertices [::gpu_obj::vertex_words $filename]

    set channel [open [format {//./%s} $port] r+]
    set code [catch {
        fconfigure $channel -mode 115200,n,8,1 -handshake none \
            -translation binary -buffering none -blocking 0
        ::gpu_spin::orbit_scene $channel $vertices $frames
    } result options]
    catch {close $channel}
    if {$code} {return -options $options $result}
}
