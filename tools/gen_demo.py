#!/usr/bin/env python3
"""Generate memory files alongside the supplied demo shaders."""
from pathlib import Path
from assembler import assemble, write_hex

ROOT = Path(__file__).resolve().parents[1]
DEMO = ROOT / "demo"


def main():
    # Q16.16 values for 1 / (index / 32). Indices below 32 are unused.
    reciprocal = [(1 << 21) // i if i >= 32 else 0 for i in range(256)]
    write_hex(DEMO / "recip.hex", reciprocal, 256, 5)
    faces = [
        ((0, 3, 2, 1), 0xf985),
        ((4, 5, 6, 7), 0x6dff),
        ((0, 4, 7, 3), 0xff49),
        ((1, 2, 6, 5), 0x3dcf),
        ((3, 7, 6, 2), 0xa47f),
        ((0, 1, 5, 4), 0xfa8f),
    ]
    corners = [
        (-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1),
        (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1),
    ]
    vertices = []
    for (a, b, c, d), color in faces:
        for index in (a, b, c, a, c, d):
            vertices.extend((value << 16) & 0xffffffff for value in corners[index])
            vertices.append(color)
    write_hex(DEMO / "cube_vertices.hex", vertices, 1024)
    for shader in sorted(DEMO.glob("*_shader.asm")):
        write_hex(shader.with_suffix(".hex"), assemble(shader.read_text()), 256)


if __name__ == "__main__":
    main()
