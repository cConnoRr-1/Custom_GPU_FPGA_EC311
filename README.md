# QUASAR — Custom FPGA GPU for EC 311

**3 Muxeteers** · Jacob Tessema, Connor, and Luke Simon

**Hardware** · Digilent Nexys A7-100T (Artix-7 XC7A100T), 100 MHz core clock

[GitHub repository](https://github.com/cConnoRr-1/Custom_GPU_FPGA_EC311) · [Keynote slides](QUASAR-EC311-Keynote.pptx)

Quasar Custom GPU Demo Video: https://youtu.be/eDSxI__c8MY
[![Watch the video](https://youtu.be/eDSxI__c8MY)](https://youtu.be/eDSxI__c8MY)


QUASAR is a graphics processor built in Verilog. It can draw a rotating cube, render interactive 3D scenes such as Drone Range, and accelerate Freedoom drawing commands. In Freedoom mode, the Windows PC runs the game and sends drawing commands over USB-UART. The FPGA determines pixel coverage, samples textures, applies lighting, and sends the picture to a VGA monitor.

## Key features

- **Programmable vertex processing.** Four 32-bit SIMD lanes run one shared instruction on four different vertices. The shader uses Q16.16 fixed-point math, and primitive assembly groups every three exported vertices into one triangle.
- **Shared triangle rasterizer.** The hardware tests three triangle edges to determine which pixels to draw. Ordinary 3D scenes use a depth buffer. Freedoom wall and sprite columns and floor and ceiling spans become pairs of triangles and follow the game engine’s draw order.
- **Two render resolutions.** The 160×120 and 320×240 targets both output 640×480 VGA at about 60 Hz. Double buffering swaps completed pictures at vertical blank and fixed the disappearing rows seen during early testing.
- **On-screen FPS.** The top-right counter updates about once per second and counts newly presented frames. An old frame that VGA keeps displaying contributes zero.
- **Host loading.** The host can upload shaders, vertices, and shared parameters over UART. Freedoom uses the included Windows launcher.

## Results

- The **320×240 Freedoom bitstream** in this repository passed Vivado 2024.1 routed timing at 100 MHz. Worst setup slack was **+0.530 ns** and worst hold slack was **+0.027 ns**.
- The shared rasterizer matched **22 captured Freedoom frames pixel for pixel** across both render resolutions in simulation, with **52,674 triangles** processed. After the final framebuffer write timing change, a repeat check matched **16 frames** across the two resolutions.
- The FPGA simulation verified the FPS counter, VGA output, frame swaps, and the Doom UART path at both resolutions. These tests establish correct rendering for the captured frames. Gameplay FPS varies with scene and serial traffic.

## Quick start on Windows

### 1. Get the project and game data

Clone the repository to your Desktop from PowerShell. You can also use **Code → Download ZIP**, extract it, and name the extracted folder `Custom_GPU_FPGA_EC311`.

```powershell
cd "$env:USERPROFILE\Desktop"
git clone https://github.com/cConnoRr-1/Custom_GPU_FPGA_EC311.git
```

Download **Freedoom Phase 1+2**, extract it, and copy `freedoom1.wad` or `freedoom2.wad` into the project's `doom` folder, beside `doom-fpga.exe`. [Official Freedoom download](https://freedoom.github.io/download.html)

Connect the Nexys A7-100T **PROG/UART** USB port to the PC and its **VGA** port to a monitor. In Windows Device Manager, check **Ports (COM & LPT)** for the board’s COM port. The example below uses `COM5`.

### 2. Program the board in Vivado

**Use the included bitstream.** The [320×240 bitstream](build/vivado_320x240_doom_triangles/gpu_nexys_a7.bit) is ready to program. In Vivado, open **Hardware Manager → Open Target → Auto Connect**. Select the Artix-7 device, choose **Program Device**, and select the bitstream.

**Rebuild from source.** Open a fresh Vivado session with Artix-7 device support and paste this into the **Tcl Console**.

```tcl
cd [file join $::env(USERPROFILE) Desktop Custom_GPU_FPGA_EC311]
source vivado/build_nexys_a7_doom_triangles_320x240.tcl
```

For **160×120**, use `source vivado/build_nexys_a7_doom_triangles.tcl` after the same `cd`. The 320×240 output is `build/vivado_320x240_doom_triangles/gpu_nexys_a7.bit`. The 160×120 output is `build/vivado_doom_triangles/gpu_nexys_a7.bit`. After a successful build, program the generated file through Hardware Manager.

### 3. Start Freedoom

Close any serial monitor or other program using the COM port. Press and release **CPU RESET** on the board. Open PowerShell and run the launcher.

```powershell
cd "$env:USERPROFILE\Desktop\Custom_GPU_FPGA_EC311"
.\doom\doom-fpga.exe -fpga COM5 -iwad .\doom\freedoom1.wad
```

Replace `COM5` with your board’s port. To play Phase 2, change the filename to `freedoom2.wad`. Keep the Windows control window focused for keyboard input and watch the VGA monitor for the picture and FPS counter. The Windows launcher runs without Python.

For a first render without Freedoom, run `source vivado/build_nexys_a7.tcl` from the same project folder, program `build/vivado/gpu_nexys_a7.bit`, and press **CPU RESET** to show the cube.

## More documentation

- [Shared rasterizer, FPS display, and 2 Mbaud serial fallback](DOOM-TRIANGLES.md)
- [Freedoom controls and host protocol](DOOM.md)
- [Instruction set and memory map](ISA.md)
- [Simulation and verification](VERIFICATION.md)

<details>
<summary>Detailed RTL reference and additional build targets</summary>

## Run the RTL tests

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

Input and output coordinates use signed Q16.16. The rasterizer floors screen coordinates to integer samples. Its guard band is `[-1024, 1024)` in actual render pixels, or `[-512, 512)` in virtual shader units on the 320×240 target. It discards triangles outside that guard band, with zero area after snapping, or with any nonpositive reciprocal depth. The bounding box is viewport-clipped. The shader or host must handle triangles that cross the supported camera-space depth range if they need to remain visible. The base triangle path uses flat color. The Freedoom extension supplies textured screen strips through its own path. The design has no general-purpose fragment shader or blending.

The reciprocal LUT accepts `1 <= z < 8`. For `i = floor(32*z)` the unscaled table value is `floor(2^21/i)`, encoded as Q16.16. Outside the input range the instruction returns zero. The rasterizer saturates positive exported depth to 65,535, then interpolates with 12 extra fractional bits. Cleared depth is zero. Higher depth wins and equal depth keeps the earlier fragment. The first vertex supplies flat triangle color.

## Build for a Nexys A7

In a fresh Vivado window, open the **Tcl Console** and change into the
extracted folder that contains this README. The example assumes the repository was cloned to the Desktop.

```tcl
cd [file join $::env(USERPROFILE) Desktop Custom_GPU_FPGA_EC311]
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
last fragment write before it can be presented. See the results above for the separately built Freedoom bitstream. The 320×240 build is for the 100T board.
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

The `gpu_board` wrapper enables the cube demo by default. FPGA configuration seeds the shader and vertex RAMs. Reset restores the default registers and 36-vertex count and starts a draw using the current RAM contents. Reconfigure the FPGA or upload the supplied demo files to restore the cube after replacing its program or geometry. With `BOOT_DEMO=0` the GPU clears to the background on reset and waits for an upload. For a different board, verify the physical UART, VGA pinout, and routed timing on that target.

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

</details>
