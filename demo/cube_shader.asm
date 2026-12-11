# r1..r3 are model coordinates. r4 is RGB565.
# Rotate about Y using sin ≈ .5, cos ≈ .866.
li r5, 1
shl r5, r5, 15       # Q16.16 sin = 0.5
ori r6, r0, 56756    # Q16.16 cos ≈ 0.866
qmul r7, r1, r6
qmul r8, r3, r5
add r7, r7, r8
qmul r9, r3, r6
qmul r10, r1, r5
sub r9, r9, r10

# Tilt about X with sin ≈ .342, cos ≈ .940.
ori r5, r0, 22415
ori r6, r0, 61584
qmul r8, r2, r6
qmul r10, r9, r5
sub r8, r8, r10
qmul r11, r2, r5
qmul r9, r9, r6
add r9, r9, r11

# Uniforms r24..r26 translate camera-space x, y, z.
lui r12, 4
add r9, r9, r12
add r9, r9, r26
add r7, r7, r24
add r8, r8, r25
rcp r13, r9
qmul r7, r7, r13
qmul r8, r8, r13
lui r12, 104
qmul r7, r7, r12
qmul r8, r8, r12
lui r12, 80
add r20, r12, r7
lui r12, 60
sub r21, r12, r8
export
halt
