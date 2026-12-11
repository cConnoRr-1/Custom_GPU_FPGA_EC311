# Verification

## Nexys A7 timing revision

The first Vivado 2024.1 route on a Nexys A7-100T reported -5.423 ns of setup
slack from instruction register selection through the SIMD multiplier. The
SIMD revision registered operands, partial products, sums, and writeback.
A second Vivado route reported -2.375 ns on rasterizer triangle setup,
including paths to the depth-weight multipliers' enables and to the area
register. This revision registers coordinate differences, products, signed
area and depth-weight sums on separate clock edges.

The alternate 50 MHz target uses a PLL and a 20 ns timing period while
retaining the VGA and UART rates. Both targets still require a fresh
Vivado route to confirm setup and hold slack on the Nexys A7.

## Frame presentation revision

The old single-color-buffer design failed a regression when a clear began
during active VGA output. Pixels on the visible row changed before vertical
blank. With two color banks, the old image remains stable through the last
active row and the first visible pixel of the next frame uses the new image.
A faulted render also leaves the previous frame visible.

## 100 MHz viewport timing revision

The Nexys A7-100T route of the framebuffer revision reported -0.284 ns
setup slack. The worst path began at a vertex X register and passed
through viewport comparisons into a rasterizer DSP clock-enable pin.
The bounds now advance through registered stages while triangle area is
computed. The clipping decision uses those registered bounds, and winding
normalization takes its enable from the signed area. The raster test
covers an off-screen triangle followed by a clipped bottom-right corner.

This revision still needs a fresh Vivado route to measure 100 MHz setup
and hold slack on the board.

## 320×240 depth timing revision

The independent RAM banks passed placement and routing on a Nexys A7-100T.
The routed design reported -4.453 ns of setup slack between a depth RAM
output and a color RAM write enable. The revised depth path registers
groups of depth RAM outputs and then registers the comparison and write
payload. The scanout path retains its existing read latency. The render
controller now waits for outstanding writes before presenting the frame.
The 320×240 rasterizer schedules samples four clocks apart. Vivado still
needs to confirm timing for this revision.

## RTL simulation

`make test` passed under Icarus Verilog 14.0 development build `df626f7`. Icarus compiled the RTL in Verilog-2005 mode. The test suite includes three Python assembler tests and eleven RTL testbenches.

| Check | Result |
|---|---|
| Assembler | Literal machine words, field and operand bounds, invalid mnemonics, and program termination rules |
| Divider | 105 cases covering both signs, signed extrema, divide by zero, and sequential latency |
| SIMD lane | Arithmetic, signed Q16.16, shifts, register initialization, zero register, reciprocal range, exports, and 205 product pairs with dependent instructions |
| Rasterizer | Both windings, viewport clipping, degenerate and invalid-depth rejection, shared-edge ownership and wide setup numerators |
| VGA | RGB, sync timing, 4× scaling and wrap across an entire 800×525 timing frame |
| UART | Serialized writes, reads, busy responses and partial-packet timeout |
| Integrated core | Boot cube, runtime replacement of shader and vertex data, uniform upload, a partial SIMD batch, interpolated depth, equal-depth priority and fault reporting |
| 320×240 depth pipeline | Read and commit stages, adjacent RAM pages, final address, and nearer and equal fragments |
| Frame presentation | Active VGA pixels retain the old frame until vertical blank, and the new frame starts at the next visible pixel |
| Nexys A7 wrapper | Active-low reset, boot cube, physical VGA bus bit selection and a full scanline after rendering |
| Nexys A7 50 MHz wrapper | Modeled PLL divide and lock, boot cube, 25 MHz VGA scanline, and a complete 115200-baud UART status exchange |
| 320×240 GPU | Boot draw, last framebuffer address cleared, and a complete 640-pixel VGA scanline with 2× scaling |
| Software reference | Compared 19,200 and 76,800 color/depth pairs in the two cube modes. Each matched its own reference. The 320×240 frame differs from doubling the 160×120 frame. |

The first 320×240 Vivado build failed placement DRC REQP-1962 in a
framebuffer RAM cascade. This revision divides each plane into 37
2,048-word pages and one 1,024-word page. Structural mapping with YoWASP
Yosys verified one RAM primitive per page, with no dedicated cascade
connections. The design mapped 112 RAMB36E1s, four RAMB18E1s, and 27
DSP48E1s. The Nexys A7-100T has 135 full 36 Kb blocks. Vivado placement
and routed timing still need to be verified.

The cube image comes from the RTL framebuffer. The demo exhibits pixel-stepped edges and one pixel of an additional face color at its silhouette. Screen coordinates are snapped before rasterization.

## Artix-7 structural check

YoWASP Yosys 0.71 completed Verilog elaboration and the XC7 mapping stages through flip-flop mapping. The following command finished with zero structural problems. Both Nexys A7 wrappers reported 31 RAMB36E1s, one RAMB18E1, and 27 DSP48E1s before LUT mapping. The 50 MHz target also mapped one PLLE2_BASE and two BUFGs.

```sh
yosys -p 'read_verilog rtl/*.v; synth_xilinx -family xc7 -top gpu_nexys_a7_50mhz -run begin:map_luts; check -assert; stat'
```

Full YoWASP synthesis stalled in the ABC logic mapping stage in two tool versions. Final Vivado utilization, timing for this revision, and physical UART/VGA operation remain unverified. Stubbed Vivado commands exercised both build targets, the 20 ns PLL clock check, and bitstream gating on negative hold slack. Game compatibility has not been demonstrated.
