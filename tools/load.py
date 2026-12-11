#!/usr/bin/env python3
"""Upload assembled program and vertex words through the board UART."""
import argparse
from pathlib import Path
import struct
import time


def exchange(port, addr, value=None):
    high = (addr >> 8) | (0x80 if value is not None else 0)
    port.write(struct.pack("<BBBI", 0xa5, addr & 0xff, high, value or 0))
    response = port.read(5)
    if len(response) != 5:
        raise RuntimeError("short UART reply. Check the port, baud rate, wiring and reset.")
    tag, data = struct.unpack("<BI", response)
    if tag != 0x5a:
        raise RuntimeError(f"UART rejected address {addr:03x} (reply {tag:02x})")
    return data


def wait_idle(port, timeout):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        status = exchange(port, 0xf03)
        if not status & 1:
            return status
        time.sleep(0.02)
    raise RuntimeError("GPU remained busy past the deadline")


def words(path):
    return [int(line, 16) for line in path.read_text().split()]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port")
    parser.add_argument("program", type=Path)
    parser.add_argument("vertices", type=Path)
    parser.add_argument("count", type=int)
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("--background", type=lambda s: int(s, 0), default=0x0843)
    parser.add_argument("--uniform", type=lambda s: int(s, 0), action="append", default=[])
    args = parser.parse_args()

    try:
        import serial
        program, vertices = words(args.program), words(args.vertices)
        if not 3 <= args.count <= 255 or args.count % 3:
            raise ValueError("vertex count must be a positive multiple of three up to 255")
        if not 1 <= len(program) <= 256 or not args.count*4 <= len(vertices) <= 1024:
            raise ValueError("program or vertex file has the wrong word count")
        if any(not 0 <= word <= 0xffffffff for word in program + vertices):
            raise ValueError("memory words must be unsigned 32-bit values")
        if len(args.uniform) > 8 or any(not -(1 << 31) <= n <= 0xffffffff for n in args.uniform):
            raise ValueError("supply up to eight Q16.16 uniform words")
        if not 0 <= args.background <= 0xffff:
            raise ValueError("background must be an RGB565 word")
        with serial.Serial(args.port, args.baud, timeout=1, write_timeout=1) as port:
            port.reset_input_buffer()
            wait_idle(port, 10)
            for address, value in enumerate(program):
                exchange(port, address, value)
            for index in range(args.count * 4):
                exchange(port, 0x400 + index, vertices[index])
            for i in range(8):
                value = args.uniform[i] if i < len(args.uniform) else 0
                exchange(port, 0x800 + i, value & 0xffffffff)
            exchange(port, 0xf00, args.count)
            exchange(port, 0xf02, args.background)
            exchange(port, 0xf01, 1)
            if wait_idle(port, 10) & 2:
                raise RuntimeError("GPU reported a draw fault")
        print(f"Rendered {args.count // 3} submitted triangles")
    except (ImportError, OSError, ValueError, RuntimeError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
