# Convenience shader for screen-space geometry and rasterizer diagnostics.
# r1, r2: screen x/y in Q16.16. r3: positive reciprocal depth.
add r20, r1, r24
add r21, r2, r25
add r13, r3, r0
export
halt
