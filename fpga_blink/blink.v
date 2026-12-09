module blink(input clkp_i, output led_o);
  reg [24:0] cnt;
  reg led_r;
  always @(posedge clkp_i) begin
    if (cnt == 25'd24_999_999) begin
      cnt   <= 25'd0;
      led_r <= ~led_r;
    end else begin
      cnt <= cnt + 1'b1;
    end
  end
  assign led_o = led_r;
endmodule
