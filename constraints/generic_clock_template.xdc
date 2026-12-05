# Generic clock template. Confirm the real oscillator frequency and add the pin for your board.
create_clock -name clk100 -period 10.000 [get_ports clk100]
# set_property PACKAGE_PIN <pin> [get_ports clk100]
# set_property IOSTANDARD <standard> [get_ports clk100]
