// Image A: real altremote_update IP. Writes usr_defaddr_en=1, then Flash_Start_address=0x80000,
// reads the address back (sent on the UART for verification), then pulses reconfig.
// Heartbeat 0xA5 while idle; the three readback bytes then 0x5C afterwards.
module ruip_a(input wire clk, output wire led, output wire uart_tx);

  // ---- UART TX, 115200 @ 24 MHz ----
  reg [15:0] ucnt; reg [3:0] bn; reg txbusy; reg [9:0] sr;
  reg [23:0] hb;
  wire hb_tick = (hb == 24'd4_999_999);
  always @(posedge clk) hb <= hb_tick ? 24'd0 : hb + 1'b1;
  reg [7:0] hb_byte = 8'hA5;
  always @(posedge clk) begin
    if (!txbusy) begin
      if (hb_tick) begin sr <= {1'b1, hb_byte, 1'b0}; txbusy <= 1'b1; bn <= 4'd0; ucnt <= 16'd0; end
    end else if (ucnt == 16'd433) begin
      ucnt <= 16'd0; sr <= {1'b1, sr[9:1]}; bn <= bn + 1'b1;
      if (bn == 4'd9) txbusy <= 1'b0;
    end else ucnt <= ucnt + 1'b1;
  end
  assign uart_tx = txbusy ? sr[0] : 1'b1;
  assign led = ~txbusy;

  // ---- controller: every step gated on IP busy, with retry on timeout ----
  localparam P_USRDEF = 3'b001, P_ADDR = 3'b100;
  localparam S_WAIT=4'd0, S_WP1=4'd1, S_B1H=4'd2, S_B1L=4'd3, S_SET=4'd4,
             S_WP2=4'd5, S_B2H=4'd6, S_B2L=4'd7, S_RD=4'd8, S_BRH=4'd9,
             S_BRL=4'd10, S_EMIT=4'd11, S_RC=4'd12;
  reg [3:0] st = S_WAIT;
  reg [23:0] data_in; reg [2:0] param;
  reg write_param, read_param, reconfig, ip_reset;
  reg [23:0] to; reg [31:0] wait_cnt; reg [1:0] txsel;
  wire ip_busy; wire [28:0] dout;

  always @(posedge clk) begin
    ip_reset <= (wait_cnt < 32'd200);
    case (st)
      S_WAIT: begin wait_cnt <= wait_cnt + 1'b1; to <= 24'd0;
              if (wait_cnt == 32'd25_000_000) begin st <= S_WP1; param <= P_USRDEF; data_in <= 24'd1; end end
      S_WP1:  begin write_param <= 1'b1; st <= S_B1H; to <= 24'd0; end
      S_B1H:  begin write_param <= 1'b0;
              if (ip_busy) begin st <= S_B1L; to <= 24'd0; end
              else if (to == 24'd400000) st <= S_WP1; else to <= to + 1'b1; end
      S_B1L:  if (!ip_busy) begin st <= S_SET; to <= 24'd0; end
              else if (to == 24'd400000) st <= S_WP1; else to <= to + 1'b1;
      S_SET:  begin param <= P_ADDR; data_in <= 24'h080000;
              if (to == 24'd20000) begin st <= S_WP2; to <= 24'd0; end else to <= to + 1'b1; end
      S_WP2:  begin write_param <= 1'b1; st <= S_B2H; to <= 24'd0; end
      S_B2H:  begin write_param <= 1'b0;
              if (ip_busy) begin st <= S_B2L; to <= 24'd0; end
              else if (to == 24'd400000) st <= S_WP2; else to <= to + 1'b1; end
      S_B2L:  if (!ip_busy) begin st <= S_RD; to <= 24'd0; end
              else if (to == 24'd400000) st <= S_WP2; else to <= to + 1'b1;
      S_RD:   begin read_param <= 1'b1; st <= S_BRH; to <= 24'd0; end
      S_BRH:  begin read_param <= 1'b0;
              if (ip_busy) begin st <= S_BRL; to <= 24'd0; end
              else if (to == 24'd400000) st <= S_RD; else to <= to + 1'b1; end
      S_BRL:  if (!ip_busy) begin st <= S_EMIT; txsel <= 2'd3; to <= 24'd0; end
              else if (to == 24'd400000) st <= S_RD; else to <= to + 1'b1;
      S_EMIT: if (hb_tick) case (txsel)
                2'd3: begin hb_byte <= dout[23:16]; txsel <= 2'd2; end
                2'd2: begin hb_byte <= dout[15:8];  txsel <= 2'd1; end
                2'd1: begin hb_byte <= dout[7:0];   txsel <= 2'd0; end
                2'd0: begin hb_byte <= 8'h5C; st <= S_RC; to <= 24'd0; end
              endcase
      S_RC:   begin to <= to + 1'b1;
              if (to < 24'd500000) reconfig <= 1'b1;
              else if (to < 24'd10000000) reconfig <= 1'b0;
              else begin to <= 24'd0; reconfig <= 1'b1; end end
    endcase
  end

  altremote_update u_ip(.clock(clk), .data_in(data_in), .param(param), .read_param(read_param),
    .write_param(write_param), .read_source(2'b00), .reconfig(reconfig), .reset(ip_reset),
    .reset_timer(1'b0), .ctl_nupdt(1'b0), .busy(ip_busy), .data_out(dout));
  defparam u_ip.in_data_width = 24;
  defparam u_ip.out_data_width = 29;
endmodule
