module top_b(input wire clk, output wire uart_tx, output wire led);
  ru_img #(.IMG(8'h5A), .VSEL(2'd0)) u (.clk(clk), .uart_tx(uart_tx), .led(led));
endmodule
