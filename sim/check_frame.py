"""Compare every simulated cube color and depth with a software renderer."""
from pathlib import Path
from collections import Counter
import struct
import zlib

WIDTH, HEIGHT = 160, 120


def load(path):
    return [int(word, 16) for word in Path(path).read_text().split()]


def signed32(value):
    value &= 0xffffffff
    return value - (1 << 32) if value & (1 << 31) else value


def shader(program, src, lut, render_scale=0):
    registers = [0] + list(map(signed32, src)) + [0] * 27
    vertex = None
    for word in program:
        op, d, s, t = word >> 26, (word >> 21) & 31, (word >> 16) & 31, (word >> 11) & 31
        a, b, imm = registers[s], registers[t], word & 0xffff
        if op == 14:
            shift = 16 - render_scale
            vertex = (registers[20] >> shift, registers[21] >> shift,
                      min(registers[13], 65535), registers[4] & 0xffff)
        elif op == 63:
            assert vertex is not None
            return vertex
        elif op != 0:
            alu = {
                1: lambda: a + b, 2: lambda: a - b, 4: lambda: (a * b) >> 16,
                5: lambda: imm - 65536 if imm & 32768 else imm,
                6: lambda: imm << 16, 7: lambda: a | imm,
                9: lambda: a << (imm & 31),
                10: lambda: lut[a >> 11] if 65536 <= a < 524288 else 0,
            }
            if d:
                registers[d] = signed32(alu[op]())
    raise AssertionError("shader failed to halt")


def cross(a, b, x, y):
    return (b[0]-a[0]) * (y-a[1]) - (b[1]-a[1]) * (x-a[0])


def covers(a, b, x, y):
    edge = cross(a, b, x, y)
    top_left = b[1] < a[1] or (b[1] == a[1] and b[0] > a[0])
    return edge > 0 or (edge == 0 and top_left)


def truncate(n, d):
    return (abs(n) // d) * (-1 if n < 0 else 1)


def rasterize(verts, width=WIDTH, height=HEIGHT):
    image = [(0x0843, 0)] * (width * height)
    for i in range(0, len(verts), 3):
        a, b, c = verts[i:i+3]
        area = cross(a, b, *c[:2])
        if not area or min(a[2], b[2], c[2]) <= 0:
            continue
        if area < 0:
            b, c = c, b
            area = -area
        x0 = max(0, min(a[0], b[0], c[0]))
        y0 = max(0, min(a[1], b[1], c[1]))
        x1 = min(width-1, max(a[0], b[0], c[0]))
        y1 = min(height-1, max(a[1], b[1], c[1]))
        gx = (b[2]-a[2])*(c[1]-a[1]) - (c[2]-a[2])*(b[1]-a[1])
        gy = (b[0]-a[0])*(c[2]-a[2]) - (c[0]-a[0])*(b[2]-a[2])
        origin = (a[2]*area + gx*(x0-a[0]) + gy*(y0-a[1])) << 12
        z0 = truncate(origin, area)
        dx, dy = truncate(gx << 12, area), truncate(gy << 12, area)
        for y in range(y0, y1+1):
            for x in range(x0, x1+1):
                if all(covers(u, v, x, y) for u, v in ((a,b), (b,c), (c,a))):
                    depth = max(1, min(65535, (z0 + dx*(x-x0) + dy*(y-y0)) >> 12))
                    address = y*width+x
                    if depth > image[address][1]:
                        image[address] = (a[3], depth)
    return image


def save_png(path, frame, width=WIDTH, height=HEIGHT, upscale=4):
    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name+data))

    rows = bytearray()
    for y in range(height):
        row = bytearray()
        for x in range(width):
            color = frame[y*width+x][0]
            pixel = bytes(((color >> 11) * 255 // 31,
                           ((color >> 5) & 63) * 255 // 63, (color & 31) * 255 // 31))
            row.extend(pixel * upscale)
        rows.extend((b"\0" + row) * upscale)
    header = struct.pack(">IIBBBBB", upscale*width, upscale*height, 8, 2, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                     + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def check_cube(program, mesh, lut, render_scale):
    width, height = WIDTH << render_scale, HEIGHT << render_scale
    verts = [shader(program, mesh[i:i+4], lut, render_scale) for i in range(0, 36*4, 4)]
    expected = rasterize(verts, width, height)
    suffix = "_320" if render_scale else ""
    actual = [tuple(int(word, 16) for word in line.split())
              for line in Path(f"build/cube_frame{suffix}.txt").read_text().splitlines()]
    assert len(actual) == width * height
    for i, (got, wanted) in enumerate(zip(actual, expected)):
        if got != wanted:
            raise AssertionError(f"cube pixel {i%width},{i//width}: {got} != {wanted}")
    colors = Counter(color for color, depth in actual if depth)
    assert sum(count >= 100 for count in colors.values()) == 3, colors
    save_png(Path(f"build/cube{suffix}.png"), actual, width, height, 4 >> render_scale)
    print(f"PASS {width}x{height} cube frame ({width*height:,} RGB565/depth pairs)")
    return actual


def main():
    program = load("demo/cube_shader.hex")
    mesh = load("demo/cube_vertices.hex")
    lut = load("demo/recip.hex")
    low = check_cube(program, mesh, lut, 0)
    high = check_cube(program, mesh, lut, 1)
    assert any(color != low[(i // 320 // 2)*160 + (i % 320)//2][0]
               for i, (color, _) in enumerate(high)), "320x240 frame is only a scaled low-resolution frame"


if __name__ == "__main__":
    main()
