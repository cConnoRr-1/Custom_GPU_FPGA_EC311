PYTHON ?= python3
IVERILOG ?= iverilog
VVP ?= vvp
DOOM_WARP ?= 1 1
RTL := $(wildcard rtl/*.v)
TESTS := divider lane raster vga fps_overlay uart gpu depth_pipeline frame_present nexys_a7 nexys_a7_50mhz highres
.PHONY: all assets test clean
all: test
assets:
	$(PYTHON) tools/gen_demo.py
test: assets $(addprefix build/tb_,$(TESTS))
	$(PYTHON) sim/test_assembler.py
	@set -e; for tb in $(TESTS); do $(VVP) build/tb_$$tb; done
	$(PYTHON) sim/check_frame.py
build/tb_%: sim/tb_%.v $(RTL) sim/xilinx_clock_model.v
	mkdir -p build
	$(IVERILOG) -g2005 -Wall -s tb_$* -o $@ $(RTL) sim/xilinx_clock_model.v $<
clean:
	rm -rf build

# The UART bench exercises the board pins. Replay compares real Doom frames
# captured by the host backend to the indexed and RGB565 simulation output.
DOOM_SIM := $(RTL) sim/tb_doom_frames.v
.PHONY: doom-uart doom-replay
doom-uart: build/tb_doom_uart build/tb_doom_uart_high build/tb_doom_uart_slow
	$(VVP) build/tb_doom_uart
	$(VVP) build/tb_doom_uart_high
	$(VVP) build/tb_doom_uart_slow

build/tb_doom_uart_high: sim/tb_doom_uart.v $(RTL)
	mkdir -p build
	$(IVERILOG) -g2005 -s tb_doom_uart -P tb_doom_uart.SCALE=1 -o $@ $(RTL) $<

build/tb_doom_uart_slow: sim/tb_doom_uart.v $(RTL)
	mkdir -p build
	$(IVERILOG) -g2005 -s tb_doom_uart -P tb_doom_uart.DIVISOR=50 -o $@ $(RTL) $<

doom-replay: capture-doom-frames build/tb_doom_frames build/tb_doom_frames_high
	$(VVP) build/tb_doom_frames +dir=build/doom160 +frames=8
	$(VVP) build/tb_doom_frames_high +dir=build/doom320 +frames=8

capture-doom-frames:
	test -f "$(WAD)"
	$(MAKE) -C doom/doomgeneric -f Makefile.fpga capture
	mkdir -p build/doom160 build/doom320
	doom/doom-capture -iwad "$(WAD)" -config build/doom160/doom.cfg -warp $(DOOM_WARP) -nosound -fpgacapture build/doom160 -fpgaresolution 160 -fpgaframes 8
	doom/doom-capture -iwad "$(WAD)" -config build/doom320/doom.cfg -warp $(DOOM_WARP) -nosound -fpgacapture build/doom320 -fpgaresolution 320 -fpgaframes 8

build/tb_doom_frames_high: $(DOOM_SIM)
	mkdir -p build
	$(IVERILOG) -g2005 -s tb_doom_frames -P tb_doom_frames.SCALE=1 -o $@ $(DOOM_SIM)

# Reuse the same captured WAD frames and independent reference image.
.PHONY: doom-triangle-uart doom-triangle-replay capture-doom-frames
doom-triangle-uart: build/tb_doom_triangle_uart build/tb_doom_triangle_uart_high
	$(VVP) build/tb_doom_triangle_uart
	$(VVP) build/tb_doom_triangle_uart_high

build/tb_doom_triangle_uart: sim/tb_doom_uart.v $(RTL)
	mkdir -p build
	$(IVERILOG) -g2005 -s tb_doom_uart -P tb_doom_uart.TRIANGLES=1 -o $@ $(RTL) $<

build/tb_doom_triangle_uart_high: sim/tb_doom_uart.v $(RTL)
	mkdir -p build
	$(IVERILOG) -g2005 -s tb_doom_uart -P tb_doom_uart.TRIANGLES=1 -P tb_doom_uart.SCALE=1 -o $@ $(RTL) $<

doom-triangle-replay: capture-doom-frames build/tb_doom_triangles build/tb_doom_triangles_high
	$(VVP) build/tb_doom_triangles +dir=build/doom160 +frames=8 +expect_triangles
	$(VVP) build/tb_doom_triangles_high +dir=build/doom320 +frames=8 +expect_triangles

build/tb_doom_triangles: $(DOOM_SIM)
	mkdir -p build
	$(IVERILOG) -g2005 -s tb_doom_frames -P tb_doom_frames.TRIANGLES=1 -o $@ $(DOOM_SIM)

build/tb_doom_triangles_high: $(DOOM_SIM)
	mkdir -p build
	$(IVERILOG) -g2005 -s tb_doom_frames -P tb_doom_frames.TRIANGLES=1 -P tb_doom_frames.SCALE=1 -o $@ $(DOOM_SIM)
