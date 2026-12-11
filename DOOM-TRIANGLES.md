# Freedoom on the shared triangle rasterizer

This build converts every textured Doom wall or sprite column and every
floor or ceiling span into two screen-space triangles on the FPGA.
The same rasterizer used by the cube and Drone Range computes triangle
coverage. Its fragments provide the destination addresses. The Doom
texture engine samples the corresponding texels, applies lighting, and
writes the indexed result to the shared framebuffer.

The Windows engine still determines visibility and command order. That
order handles overlap for Doom, so this mode skips triangle depth setup
and the depth comparison. The strips enter after the SIMD vertex shader
because the engine supplies screen coordinates. Menus, HUD corrections,
and the title screen can still use literal pixel writes.

The original direct Doom renderer remains available through the previous
Tcl scripts. The triangle-mode scripts use a separate output directory
and the same Windows launcher and COM5 protocol.

## Build

Extract the project folder `artix7-gpu-doom-triangles` on the Desktop. Run
one of these targets in the Vivado Tcl Console.

```tcl
cd {C:/Users/aabatt/Desktop/artix7-gpu-doom-triangles}
source vivado/build_nexys_a7_doom_triangles.tcl
```

For 320×240, use `source vivado/build_nexys_a7_doom_triangles_320x240.tcl`
after the same `cd`. In Vivado Hardware Manager, program the
`gpu_nexys_a7.bit` from `build/vivado_doom_triangles` for 160×120 or
`build/vivado_320x240_doom_triangles` for 320×240. The script writes the
bitstream after the routed setup and hold checks pass.

## FPS display

The upper-right `FPS nn` label counts completed frames actually presented
on VGA. The FPGA measures one second of core clock time and updates the
label at vertical blank. A repeated VGA refresh contributes zero new
frames. The label shows `00` until a measurement is ready and while no
new frames are presented. It uses scanout logic, so it does not change
framebuffer contents or require any change to the Windows launcher.

The Doom pixel write now passes through a one-cycle register before it
reaches the banked framebuffer. Presentation waits for that write to
finish. This breaks the FIFO-to-BRAM path identified in the 320×240
Vivado timing report without changing the 100 MHz target.

## Play

Copy `freedoom1.wad` or `freedoom2.wad` into the project's `doom` folder.
Close the program that was using COM5 and press and release CPU RESET.
Run the launcher from PowerShell.

```powershell
cd "C:\Users\aabatt\Desktop\artix7-gpu-doom-triangles"
.\doom\doom-fpga.exe -fpga COM5 -iwad .\doom\freedoom1.wad
```

Change the WAD filename to switch campaigns. The launcher detects the
resolution from the board. If you used the 2 Mbaud fallback previously,
set `doom_uart_baud 2000000` in Vivado before sourcing the build script
and launch with `-fpgabaud 2000000`.

## Signals and testing

- `doom_draw.v` derives the strip rectangle from the linear address,
  submits its two triangles, and accepts raster fragments when ready to
  sample the next texel. Texture position advances once per accepted
  fragment. The top-left edge rule divides ownership across the diagonal.
- `gpu_top.v` selects the triangle source. The triangle rasterizer sends
  indexed Doom writes through the retained Doom texturing unit and sends
  ordinary flat-shaded geometry through the existing depth buffer.
- `make doom-triangle-uart` sends back-to-back full-width textured spans on
  the board's serial pins in simulation. It checks the VGA pixel at the
  end of a span, frame presentation, and rejection of a span that crosses
  a row.
- `make doom-triangle-replay WAD=/path/to/freedoom1.wad` verifies captured
  gameplay against the software framebuffer at both resolutions. It
  also counts the triangles accepted by the shared rasterizer. Use
  `DOOM_WARP=1` with Phase 2.

Vivado routing and physical VGA play still need verification for this
new bitstream. The working direct renderer provides a hardware baseline.

### Verification results

Eight captured Phase 1 frames and three Phase 2 frames matched the
software framebuffer pixel for pixel at each resolution. The four
replays recorded 52,674 triangles entering the shared rasterizer.
The direct Doom UART tests and the full original triangle GPU test
suite also passed. The new 6 Mbaud UART tests passed at both resolutions.

### Resource check

Artix-7 structural mapping retained 47 RAMB36 and two RAMB18 blocks at
160×120, and 128 RAMB36 and five RAMB18 blocks at 320×240. Yosys reported
zero structural problems in both builds. These are mapping results.
Vivado still has to verify placement and timing.
