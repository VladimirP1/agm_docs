// Remote-update demo image: sends IMG every 100 ms on the UART, then after 5 s
// points the remote-update address register at OTHER and reconfigures the FPGA.
// Mode 1: usr_defaddr_en = 1, Flash_Start_address = OTHER.
module ru_img #(
  parameter [23:0] OTHER = 24'h000000,
  parameter [7:0]  IMG   = 8'h01,
  parameter [1:0]  VSEL  = 2'd1
)(
  input  wire clk,          // PIN_25 24 MHz
  output wire uart_tx,      // PIN_10
  output wire led           // PIN_76: steady = image A, blinking = image B
);
  // ---------------- UART TX 115200 8N1 ----------------
  localparam [20:0] INC16 = 21'd618475;
  reg [24:0] acc;
  wire tick = (acc + INC16) >= 25'h100_0000;
  always @(posedge clk) acc <= (acc + INC16) & 25'h0FF_FFFF;

  reg [1:0] txs; reg [3:0] tcnt; reg [2:0] tbit; reg [7:0] tsh; reg tx_d = 1'b1;
  reg send;
  always @(posedge clk) begin
    case (txs)
      2'd0: begin tx_d <= 1'b1; if (send) begin tsh <= IMG; tcnt <= 0; txs <= 2'd1; end end
      2'd1: begin tx_d <= 1'b0; if (tick) if (tcnt==15) begin tcnt<=0; tbit<=0; txs<=2'd2; end else tcnt<=tcnt+1; end
      2'd2: begin tx_d <= tsh[tbit]; if (tick) if (tcnt==15) begin tcnt<=0; if (tbit==7) txs<=2'd3; else tbit<=tbit+1; end else tcnt<=tcnt+1; end
      2'd3: begin tx_d <= 1'b1; if (tick) if (tcnt==15) txs<=2'd0; else tcnt<=tcnt+1; end
    endcase
  end
  assign uart_tx = tx_d;

  // 100 ms send tick
  reg [22:0] c100;
  wire t100 = (c100 == 23'd4_999_999);
  always @(posedge clk) begin
    c100 <= t100 ? 23'd0 : c100 + 1'b1;
    send <= t100 && (txs == 2'd0);
  end

  // 5 s reboot tick
  reg [27:0] c5;
  wire t5 = (c5 == 28'd249_999_999);
  always @(posedge clk) c5 <= t5 ? 28'd0 : c5 + 1'b1;

  // LED: A steady on, B blinking (1 Hz)
  reg [23:0] hb; reg led_r;
  always @(posedge clk) begin
    if (hb == 24'd4_999_999) begin hb <= 24'd0; led_r <= ~led_r; end else hb <= hb + 1'b1;
  end
  assign led = (IMG == 8'h01) ? 1'b1 : led_r;

  // ---------------- remote update via alta_boot (flash-stored vectors) ----------------
  reg [1:0] vsel; reg boot_req;
  alta_boot boot (
    .i_boot(boot_req),
    .im_vector_sel(vsel),
    .i_osc_enb(1'b0),
    .o_osc()                    // Supra route_design segfaults if this net is used; partition keeps the block
  );

  reg [4:0] rstc = 5'd31;
  always @(posedge clk) if (rstc != 0) rstc <= rstc - 1'b1;
  wire por = (rstc != 0);

  reg [2:0] st = 3'd0;
  always @(posedge clk) begin
    vsel <= VSEL;
    case (st)
      3'd0: if (!por && t5) begin boot_req <= 1'b1; st <= 3'd1; end   // hold i_boot
      3'd1: st <= 3'd1;
    endcase
  end
endmodule
