# Artix-7 FPGA GPU

A programmable four-lane vertex processor with a fixed-function triangle rasterizer and VGA scanout. The power-on demo shades a colored 3D cube from model-space vertices. The host can replace the program, geometry, and uniforms over UART or a synchronous word bus.

The Doom extension and its two Nexys A7 targets are documented in [DOOM.md](DOOM.md).

## Quick start

Run from the project directory with Python 3, Make, and Icarus Verilog (`iverilog` and `vvp`).

```sh
make test
```

The tests regenerate the supplied memory images, run the assembler and RTL test suites, and compare both simulated cube framebuffers against a software renderer. The simulation writes `build/cube_frame.txt` with RGB565 and depth words and `build/cube.png` with the color image scaled 4×. The 320×240 test writes `build/cube_frame_320.txt` and `build/cube_320.png`. The VGA test checks scanout separately over a full 800×525 timing frame.

```sh
make assets
python3 tools/assembler.py demo/cube_shader.asm demo/cube_shader.hex
```

The checked-in hex files contain one word per line with no byte swap. Use `make assets` to reproduce the cube, screen-space example, and reciprocal table.

## Pipeline

| Stage | Implementation |
|---|---|
| Vertex input | The controller fetches batches of up to four vertices from the 1,024-word input RAM. Each vertex has four 32-bit words. |
| Programmable vertex shading | Four 32-bit lanes execute the same instruction against independent sets of 32 registers. Instruction fetch uses a shared 256-word RAM. Arithmetic separates operand reads, result selection, and register writeback. Multiplication uses two additional clocks for partial products and their first sum. |
| Projection | The shader uses signed Q16.16 arithmetic and a reciprocal lookup on positive camera-space depth. The demo performs two rotations, a translation, and a perspective projection. |
| Primitive assembly | Exports drain in lane order. Every three successive vertices form one triangle, including across SIMD batch boundaries. |
| Triangle setup | The rasterizer snaps coordinates to integers, normalizes winding, clips the bounding box to the viewport, and calculates the edge and reciprocal-depth planes across separate clock stages. One 56-cycle restoring divider is reused for the origin and two depth gradients. |
| Pixel traversal | Edge and depth values advance using additions. Each edge follows the top-left ownership rule. Covered samples are sent to the depth test, with a gap between successive reads. |
| Storage and scanout | Two 160×120 RGB565 color buffers alternate between drawing and VGA scanout. One 16-bit reciprocal depth buffer is reused for drawing. VGA repeats each color in a 4×4 block for 640×480 output. |

With a 100 MHz input clock the default scanout uses a 25 MHz enable, 800 clocks per line and 525 lines per frame, for about 59.52 Hz. Syncs are active-low. A completed frame becomes visible at the start of vertical blank. The display holds the last completed frame while the GPU clears and draws into the other buffer. A draw fault retains the previous visible frame.

Input and output coordinates use signed Q16.16. The rasterizer floors screen coordinates to integer samples. Its guard band is `[-1024, 1024)` in actual render pixels, or `[-512, 512)` in virtual shader units on the 320×240 target. It discards triangles outside that guard band, with zero area after snapping, or with any nonpositive reciprocal depth. The bounding box is viewport-clipped. The shader or host must handle triangles that cross the supported camera-space depth range if they need to remain visible. Subpixel coverage, homogeneous clipping, textures, fragment programs, blending, and game compatibility are outside the demonstrated feature set.

The reciprocal LUT accepts `1 <= z < 8`. For `i = floor(32*z)` the unscaled table value is `floor(2^21/i)`, encoded as Q16.16. Outside the input range the instruction returns zero. The rasterizer saturates positive exported depth to 65,535, then interpolates with 12 extra fractional bits. Cleared depth is zero. Higher depth wins and equal depth keeps the earlier fragment. The first vertex supplies flat triangle color.

## Build for a Nexys A7

In a fresh Vivado window, open the **Tcl Console** and change into the
extracted folder that contains this README. On a Windows machine with the
project saved in `aabatt` on the Desktop:

```tcl
cd [file join $::env(USERPROFILE) Desktop aabatt]
source vivado/build_nexys_a7.tcl
```

The script defaults to the **Nexys A7-100T** (`xc7a100tcsg324-1`). If your
board is marked **50T**, enter `set nexys_variant 50` before sourcing the
script. Use the folder containing the `vivado` subfolder if your ZIP
extractor added a directory level.

On success, select `build/vivado/gpu_nexys_a7.bit` in Vivado Hardware
Manager for the FPGA on the **PROG/UART** USB connection. After
programming, press and release the board's **CPU RESET** button to launch
the cube on its VGA connector. The wrapper uses the top four bits of each
RGB565 channel with the board's 12-bit VGA DAC. It uses the onboard
100 MHz clock and USB-UART at 115200 baud.

The provided pin map follows [Digilent's Nexys A7-100T constraints](https://github.com/Digilent/digilent-xdc/blob/master/Nexys-A7-100T-Master.xdc)
and the [Nexys A7-50T constraints](https://github.com/Digilent/digilent-xdc/blob/master/Nexys-A7-50T-Master.xdc).

### 320×240 rendering on Nexys A7-100T

Run the separate high-resolution build in a fresh Vivado Tcl Console from
the project directory.

```tcl
source vivado/build_nexys_a7_320x240.tcl
```

On success, program `build/vivado_320x240/gpu_nexys_a7.bit`. The VGA
connector still outputs 640×480 at about 60 Hz, with each rendered pixel
displayed as a 2×2 block. Double buffering and 16-bit reciprocal depth
remain active. The established shaders and host scripts continue to use
160×120 virtual viewport units. The rasterizer doubles the Q16.16 screen
coordinates before snapping to actual pixels, so the improvement comes
from rendering more pixels.

YoWASP Yosys mapped four 18 Kb blocks and 112 of the XC7A100T's 135 whole
36 Kb blocks before LUT mapping. Each frame buffer is split into 38
independent pages, with a one-hot read multiplexer in fabric. The pages
fit single block RAMs and do not use the dedicated RAM cascade. The
320×240 fragment path registers grouped depth reads and the depth test
before writing the target banks. The rasterizer spaces samples four clocks
apart so a new read can see the previous write. The frame waits for the
last fragment write before it can be presented. This revision still needs
an actual Vivado route to confirm 100 MHz timing. The 320×240 build is for the 100T board.
The regular Nexys build remains the 160×120 target.

### First-render build at 50 MHz

If the 100 MHz route reports negative slack, use the separate 50 MHz target
in a fresh Vivado window. Start from the extracted folder in the Tcl Console.

```tcl
source vivado/build_nexys_a7_50mhz.tcl
```

This target derives a real 50 MHz clock from the board's 100 MHz oscillator
using the on-chip PLL. It uses a divide-by-two pixel enable and 434 core
clocks per UART bit, retaining 25 MHz VGA timing and nominal 115200 baud.
On success, program `build/vivado_50mhz/gpu_nexys_a7_50mhz.bit` and press
and release **CPU RESET**. The script verifies the 20 ns generated clock
and checks routed setup and hold slack. If slack is negative, it saves the
failing paths in `build/vivado_50mhz/routed_paths.rpt`.

## Build for another board

Run Vivado on a host that supports your installed Vivado release. Install the device support for your actual part. The commands below use an Artix-7 35T part and a 100 MHz input clock as an example.

```sh
vivado -mode batch -source vivado/build.tcl -tclargs xc7a35tcpg236-1 synth
```

For hardware, copy `vivado/board.template.xdc` and fill in the pins and I/O standards using the schematic and bank voltages. The script supplies the core clock constraint. Adapt the board wrapper if the VGA connector exposes fewer than 5/6/5 DAC bits, keeping the most significant bits of each color. Use the board's VGA resistor DAC or an equivalent external DAC. The UART pins are logic-level UART. Provide the active-low reset signal and hold it low during startup before releasing it.

```sh
vivado -mode batch -source vivado/build.tcl \
  -tclargs xc7a35tcpg236-1 bit vivado/my-board.xdc 100 4 868
```

The last arguments are input clock MHz, pixel clock divider (at least 2), and UART clocks per bit. Defaults are 100, 4, and 868 for roughly 115200 baud. For another oscillator, select dividers that preserve the video and UART rates or supply the core with a suitable clock. A compatible monitor must accept the selected pixel rate. Use the reports under `build/vivado/` to examine routed timing, unconstrained paths, resource fit, and DRCs before programming `gpu_board.bit` via Vivado Hardware Manager. Review the external I/O constraints for the target board.

The `gpu_board` wrapper enables the cube demo by default. FPGA configuration seeds the shader and vertex RAMs. Reset restores the default registers and 36-vertex count and starts a draw using the current RAM contents. Reconfigure the FPGA or upload the supplied demo files to restore the cube after replacing its program or geometry. With `BOOT_DEMO=0` the GPU clears to the background on reset and waits for an upload. The physical UART, VGA output, pinout, Vivado implementation, and target clock timing need verification on the chosen board.

## Upload a runtime program

On Windows, the project includes a USB UART uploader for the Vivado Tcl
Console. Change to the project folder, then select the board's COM port:

```tcl
source gpu_serial.tcl
gpu_render_cube COM5
source gpu_spin.tcl
gpu_spin_cube COM5
```

The first command sequence loads and shifts the cube. The second rotates
it by one turn with a shader driven by host-supplied angle values.


Install PySerial in the Python environment used for the loader. Replace the serial port below with the board's port. This example changes the cube's Q16.16 X translation by +0.5 and triggers a fresh render.

```sh
python3 tools/load.py /dev/ttyUSB0 demo/cube_shader.hex demo/cube_vertices.hex 36 \
  --uniform 0x00008000
```

See [ISA and host protocol](ISA.md) for instruction encodings, synchronous bus timing, UART framing, and memory layout. See [Verification](VERIFICATION.md) for the checks actually run on this release.
