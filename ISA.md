# Instruction set and host protocol

## Vertex program ABI

All lanes share a program counter. Each batch starts at instruction word 0. At batch setup each active lane receives its source vertex in `r1=x, r2=y, r3=z, r4=color`. The host supplies the same eight words in `r24` through `r31` to all lanes. Other registers start at zero. `r0` reads as zero and ignores writes.

A program issues exactly one `EXPORT` followed by `HALT` within its 256 words. `EXPORT` snapshots `r20` (screen X), `r21` (screen Y), `r13` (reciprocal depth), and `r4[15:0]` (RGB565) for each active lane while the controller drains that batch. Primitive assembly backpressure may stall export. Arithmetic reaches all four lanes, with exports from inactive tail lanes suppressed. One draw uses one shader with straight-line control flow.

Screen X and Y are expressed in the 160×120 virtual viewport. The optional
320×240 build doubles them before snapping and keeps the same shader and
host ABI. That target accepts virtual X and Y in [-512, 512) before the
scale so physical coordinates remain within the rasterizer guard band.

## Encoding

Bits `31:26` always hold the six-bit opcode. The three register fields are `25:21` (destination), `20:16` (source A), and `15:11` (source B). Immediates instead use `15:0` and, for shifts, only `4:0` is encoded. Unused bits are encoded as zero. Integer arithmetic wraps to 32 bits. Q16.16 multiplication returns product bits `47:16` of the signed 64-bit product, equivalent to a signed right shift and low-32-bit wrap.

| Opcode (hex) | Syntax | Operation |
|---|---|---|
| 00 | `NOP` | Advance |
| 01 | `ADD rd, ra, rb` | Add |
| 02 | `SUB rd, ra, rb` | Subtract |
| 03 | `MUL rd, ra, rb` | Low half of signed product |
| 04 | `QMUL rd, ra, rb` | Signed Q16.16 product |
| 05 | `LI rd, simm16` | Sign-extend the immediate |
| 06 | `LUI rd, uimm16` | Place immediate in bits 31:16, clear bits 15:0 |
| 07 | `ORI rd, ra, uimm16` | OR with zero-extended immediate |
| 08 | `SAR rd, ra, shift` | Arithmetic right shift by 0–31 |
| 09 | `SHL rd, ra, shift` | Left shift by 0–31 |
| 0A | `RCP rd, ra` | Q16.16 reciprocal table |
| 0B | `AND rd, ra, rb` | Bitwise AND |
| 0C | `XOR rd, ra, rb` | Bitwise XOR |
| 0E | `EXPORT` | Emit one vertex from each active lane |
| 3F | `HALT` | End batch execution |

The earlier `BNE`/export collision is resolved by reserving opcode `0E` for `EXPORT` and leaving branch instructions undefined. Example encoded words are `38000000` for `EXPORT`, `fc000000` for `HALT`, `13fee800` for `QMUL r31,r30,r29`, and `29a90000` for `RCP r13,r9`. Assemble source with the supplied assembler before uploading. It accepts decimal, `0x` hexadecimal, and `0b` binary literals, with `#` or `;` comments.

## Synchronous host bus

`gpu_top` runs a single clock domain. Hold `host_valid`, `host_write`, `host_address`, and `host_wdata` stable for a transfer until a rising clock edge with `host_ready=1`. A read (`host_write=0`) returns combinational `host_rdata` at that edge and is ready even when drawing. A write is ready while idle. Deassert the request after one accepted edge, or present the next transaction. Keep requests inactive during reset. All addresses are word addresses.

| Address (hex) | Access | Purpose |
|---|---|---|
| 000–0FF | Write | Shader instruction RAM |
| 400–7FF | Write | Vertex RAM in order X, Y, Z, color for each vertex |
| 800–807 | Write | Initial values for r24–r31 |
| F00 | Write | Vertex count, positive multiple of 3 up to 255 for a draw |
| F01 | Write | `1` clears both buffers and draws. `2` clears both buffers. |
| F02 | Write | Background color in bits 15:0, applied on the next clear |
| F03 | Read | bit 0 busy, bit 1 fault, bit 2 a completed frame has been presented since reset |

Unmapped reads return zero. Unmapped writes have no effect. A bad command or count, an unrecognized opcode, duplicate or missing export, or falling off the instruction RAM sets the fault bit. Accepted clear or draw commands reset the fault bit. Draws that fault leave the previously presented frame visible. Load every referenced instruction and vertex before starting a draw. Before each draw the core clears the off-screen color buffer and depth buffer. After all triangles finish, the color buffers swap at vertical blank and the core returns to idle. A clear-only command follows the same presentation rule.

## UART transport

The board wrapper is a stop-and-wait protocol using 8N1. Send one seven-byte request and wait for its five-byte reply before sending another.

```text
request  A5  ADDR_LO  {write bit, 3'b000, ADDR_HI[3:0]}  DATA_LE32
reply    TAG DATA_LE32
```

`5A` means the bus accepted the transfer. `E1` means the bus was unavailable, so the write had no effect. Read payload is valid for accepted reads. Accepted writes have a zero payload. Use status reads to check draw results. A framing error or a gap of 30 bit periods during a partial request discards that request. The transport uses a point-to-point serial link without a checksum.
