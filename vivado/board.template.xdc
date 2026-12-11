# Copy to a board-specific XDC and enter the real PACKAGE_PIN and IOSTANDARD
# for every port using the board schematic and Artix-7 bank voltages.
# The build script supplies create_clock based on the clock frequency argument.
# set_property -dict {PACKAGE_PIN ... IOSTANDARD ...} [get_ports clk]
# set_property -dict {PACKAGE_PIN ... IOSTANDARD ...} [get_ports reset_n]
# set_property -dict {PACKAGE_PIN ... IOSTANDARD ...} [get_ports uart_rx]
# set_property -dict {PACKAGE_PIN ... IOSTANDARD ...} [get_ports uart_tx]
# set_property -dict {PACKAGE_PIN ... IOSTANDARD ...} [get_ports hsync]
# set_property -dict {PACKAGE_PIN ... IOSTANDARD ...} [get_ports vsync]
# For each bit in red[4:0], green[5:0], blue[4:0]:
# set_property -dict {PACKAGE_PIN ... IOSTANDARD ...} [get_ports {red[4]}]
#
# If your board has fewer VGA DAC bits, adapt gpu_board to expose only
# the connected MSBs so that Vivado can constrain every top-level port.
# Define external I/O timing or asynchronous exceptions for the actual board.
