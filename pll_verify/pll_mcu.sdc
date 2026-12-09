create_clock -name clk -period 20.0 [get_ports {clk}]
create_generated_clock -name clk100 -source [get_ports {clk}] -multiply_by 2 [get_pins {u_pll|clkout0}]
