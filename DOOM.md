# Freedoom on the Nexys A7 GPU

For the shared triangle rasterizer build, see [DOOM-TRIANGLES.md](DOOM-TRIANGLES.md).

The Windows program runs the Doom engine. During gameplay it sends texture data
and draw commands to the FPGA. The new GPU unit draws textured wall and sprite
columns and floor and ceiling spans, applies lighting, and writes indexed
pixels to the shared back buffer. The GPU looks up the RGB565 palette and
presents at VGA vertical blank. Windows also runs a software shadow for menus,
the HUD, automap, fuzz effects, and the renderer comparison. The introductory
screen uses indexed image data. The original triangle and shader commands
remain available before the Doom session starts.

| Vivado script | GPU framebuffer | Doom picture inside it | VGA output |
|---|---:|---:|---:|
| `vivado/build_nexys_a7_doom.tcl` | 160×120 | 160×100 | 640×480 |
| `vivado/build_nexys_a7_doom_320x240.tcl` | 320×240 | 320×200 | 640×480 |

Both board scripts target the **Nexys A7-100T** at 100 MHz. The program detects
which bitstream is loaded. This release uses keyboard controls and has no audio.

## Build and play on Windows

1. Extract the ZIP to the Desktop so the project folder is `artix7-gpu-doom`.
   Download **Freedoom Phase 1+2** from the official site and copy
   `freedoom1.wad` from that download into the project's `doom` folder.
   [Freedoom download](https://freedoom.github.io/download.html)
2. Start a fresh Vivado session. Run this in the Tcl Console for **160×120**.

   ```tcl
   cd {C:/Users/aabatt/Desktop/artix7-gpu-doom}
   source vivado/build_nexys_a7_doom.tcl
   ```

   For **320×240**, use this source command in a fresh session after the same
   `cd`.

   ```tcl
   source vivado/build_nexys_a7_doom_320x240.tcl
   ```
3. After the script finishes, program `build/vivado_doom/gpu_nexys_a7.bit` for
   160×120 or `build/vivado_320x240_doom/gpu_nexys_a7.bit` for 320×240 in
   **Hardware Manager → Program Device**. The timing checks must pass before
   either script writes a bitstream.
4. Stop Drone Range or any serial tool using COM5. Press **CPU RESET** and
   release it. Open PowerShell and run the included Windows x64 program. A
   Python installation is unnecessary.

   ```powershell
   cd "$env:USERPROFILE\Desktop\artix7-gpu-doom"
   .\doom\doom-fpga.exe -fpga COM5 -iwad .\doom\freedoom1.wad
   ```

   Keep the Windows control window focused and look at the FPGA's VGA monitor.
   Use **Esc** to open the menu, **Enter** to select, **arrow keys** to move or
   turn, **A/D** to strafe, **Ctrl** to fire, and **Space** to use doors or
   switches. Press **CPU RESET** before launching the application again.

### Serial fallback

The default targets use a 6 Mbaud host connection. If the Windows serial driver
rejects that setting or the handshake fails with the correct bitstream, build
the same resolution with `set doom_uart_baud 2000000` before the `source`
command. After reprogramming the FPGA, start the program with
`-fpgabaud 2000000`. The fallback takes roughly three times as long to send a
frame. A frame can take substantially longer than one VGA refresh because the
serial link carries the drawing commands and any texture cache misses. Three
captured opening-room frames used about 19 KB each at 160×120 and 99 KB each
at 320×240. At 6 Mbaud this is about 31 ms and 165 ms of wire time per frame
respectively, before Windows and VGA synchronization overhead.

## Source and verification

The `doom/LICENSE` file applies to the Doom engine and its platform code.
`doom/doomgeneric` uses upstream doomgeneric commit
`e257a09527062bfb986b6e5e0780839b6cbd5b71` with the GPU backend and a native
Windows control window. Game data comes from the separate Freedoom download.
[Doomgeneric source](https://github.com/ozkl/doomgeneric)

To rebuild the x64 executable with GNU Make and Zig from the project folder,
use `make -C doom/doomgeneric -f Makefile.fpga windows`. To verify the
accelerator with Icarus Verilog and a C compiler, use `make doom-uart` and
`make doom-replay WAD=/absolute/path/to/freedoom1.wad`. The normal `make test`
still exercises the triangle GPU.

Icarus Verilog matched eight captured Freedoom frames from the first level
startup and two title screen frames against the Doom software output at each
resolution. The comparisons cover every framebuffer index and RGB565 palette
lookup. Board-level simulation exercised the serial handshake, palette update,
VGA output, and frame swap. Yosys XC7 mapping through flip-flop mapping used
47 RAMB36E1 and 2 RAMB18E1 at 160×120, and 128 RAMB36E1 and 5 RAMB18E1 at
320×240. The Windows x64 EXE was cross-compiled. Vivado place-and-route, the
Windows FTDI driver at 6 Mbaud, physical VGA, and a campaign playthrough need
board testing.

## Draw stream

Select Doom mode by sending byte `D0` from the idle state. The board replies
`B0` for 160×120 or `B1` for 320×240. Multi-byte fields are little-endian.
Pixel addresses are linear in framebuffer order.

| Command | Bytes after opcode |
|---|---|
| `01` texture upload | 16-bit RAM address, 16-bit length, that many bytes |
| `02` palette | 256 RGB565 words for the back buffer |
| `03` column | 24-bit destination, 16-bit length, 16-bit texture base, 8-bit light page, 32-bit fraction, 32-bit step |
| `04` span | Same layout as column, with packed 6.10 texture coordinates |
| `05` literal | 24-bit destination, 16-bit length, that many palette indices |
| `06` present | None. The board sends `B2` after the vertical blank swap. |

The 64 KiB texture RAM gives columns the first 24 KiB, 64×64 flats the next
32 KiB, and light lookup pages the final 8 KiB. The texture unit samples one
index per destination pixel and then applies the selected light table. A
stream fault replies `E3`, retains the displayed frame, and requires a reset
before another session.
