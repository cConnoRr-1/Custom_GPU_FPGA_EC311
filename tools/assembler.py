#!/usr/bin/env python3
"""Assemble the Artix-7 GPU's 32-bit, straight-line vertex ISA."""
import argparse
from pathlib import Path
import re

RRR = dict(add=1, sub=2, mul=3, qmul=4, and_=11, xor=12)
RRR["and"] = RRR.pop("and_")
NULLARY = {"nop": 0, "export": 14, "halt": 63}


def register(token):
    if not re.fullmatch(r"r(?:[0-9]|[12][0-9]|3[01])", token):
        raise ValueError(f"invalid register {token!r}")
    return int(token[1:])


def immediate(token, minimum, maximum):
    value = int(token, 0)
    if not minimum <= value <= maximum:
        raise ValueError(f"immediate {value} outside [{minimum}, {maximum}]")
    return value & 0xffff


def encode(op, args):
    if op in NULLARY:
        if args:
            raise ValueError(f"{op} takes no operands")
        return NULLARY[op] << 26
    if op in RRR:
        d, a, b = map(register, args)
        return (RRR[op] << 26) | (d << 21) | (a << 16) | (b << 11)
    if op in ("li", "lui"):
        d, value = args
        low, high = (-32768, 32767) if op == "li" else (0, 65535)
        return ((5 if op == "li" else 6) << 26) | (register(d) << 21) | immediate(value, low, high)
    if op in ("ori", "sar", "shl"):
        d, a, value = args
        opcode = {"ori": 7, "sar": 8, "shl": 9}[op]
        return (opcode << 26) | (register(d) << 21) | (register(a) << 16) | immediate(value, 0, 65535 if op == "ori" else 31)
    if op == "rcp":
        d, a = map(register, args)
        return (10 << 26) | (d << 21) | (a << 16)
    raise ValueError(f"unknown mnemonic {op!r}")


def assemble(source):
    words = []
    operations = []
    for line_number, raw in enumerate(source.splitlines(), 1):
        line = re.split(r"[#;]", raw, maxsplit=1)[0].strip().lower()
        if not line:
            continue
        op, *args = line.replace(",", " ").split()
        try:
            words.append(encode(op, args))
        except ValueError as exc:
            raise ValueError(f"line {line_number}: {exc}") from exc
        operations.append(op)
    if len(words) > 256:
        raise ValueError("program exceeds 256 words")
    if operations[-1:] != ["halt"] or operations.count("halt") != 1:
        raise ValueError("program must end with its only HALT")
    if operations.count("export") != 1:
        raise ValueError("program must contain exactly one EXPORT")
    return words


def write_hex(path, words, size, digits=8):
    values = [*words]
    values.extend([0] * (size - len(values)))
    path.write_text("".join(f"{word:0{digits}x}\n" for word in values))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        write_hex(args.output, assemble(args.source.read_text()), 256)
    except (ValueError, OSError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
