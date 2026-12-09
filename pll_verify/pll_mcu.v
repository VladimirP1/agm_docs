// MCU-based blink: hard Cortex-M3 (EXT master) -> AHB-Lite LED register.
// Firmware boots from SPI flash at 0x060000 and toggles the LED register.
module pll_mcu(
  input  wire clk,        // 50 MHz board clock
  output wire led,
  output wire uartTx,
  input  wire uartRx,     // 115200 debug UART
  input  wire swclk,
  inout  wire swdio,
  output wire flashCs,
  output wire flashCk,
  inout  wire flashD0,
  input  wire flashD1
);

  reg [15:0] por = 16'd0;
  always @(posedge clk) if (por != 16'hFFFF) por <= por + 1'b1;
  wire pll_rstn = por[10];

  wire fb, clk100, lock;
  pll1 u_pll (
    .clkin(clk), .clkfb(fb), .clkfbout(fb),
    .pfden(1'b1), .resetn(pll_rstn),
    .phasecounterselect(3'b000), .phaseupdown(1'b0), .phasestep(1'b0),
    .scanclk(1'b0), .scanclkena(1'b0), .scandata(1'b0), .configupdate(1'b0),
    .clkout0(clk100), .clkout1(), .clkout2(), .clkout3(), .clkout4(),
    .lock(lock), .scandataout(), .scandone(), .phasedone()
  );

  reg [2:0] lock_sync = 3'd0;
  always @(posedge clk100) lock_sync <= {lock_sync[1:0], lock};
  reg [15:0] por100 = 16'd0;
  always @(posedge clk100)
    if (!lock_sync[2]) por100 <= 16'd0;
    else if (por100 != 16'hFFFF) por100 <= por100 + 1'b1;
  wire cpu_rst_n = lock_sync[2] && (por100 == 16'hFFFF);

  // ---------------- MCU ----------------
  wire [7:0]  gpio0_o, gpio1_o, gpio2_o;
  wire [7:0]  ngpen0, ngpen1, ngpen2;
  wire        f_si_oe, f_so_oe, f_wpn_oe, f_holdn_oe;
  wire        flash_d0_out;
  wire        swdo, swdoen;

  wire [1:0]  htrans, hresp;
  wire [31:0] haddr, hwdata, hrdata;
  wire        hwrite, hsel, hready_in, hready_out;
  wire [2:0]  hsize;

  assign swdio    = swdoen ? swdo : 1'bz;
  assign flashD0  = f_si_oe ? flash_d0_out : 1'bz;

  alta_mcu_m3 #(.FLASH_BIAS(24'h060000), .CLK_FREQ(8'h32)) mcu (
    .CLK(clk100), .POR_n(cpu_rst_n), .EXT_CPU_RST_n(cpu_rst_n),
    .JTRST_n(1'b1), .JTCK(swclk), .JTDI(1'b1), .JTMS(swdio), .JTDO(),
    .SWDO(swdo), .SWDOEN(swdoen),
    .UART_RXD(uartRx), .UART_CTS_n(1'b0), .UART_TXD(uartTx), .UART_RTS_n(),
    .EXT_RAM_EN(1'b0), .EXT_RAM_WR(1'b0), .EXT_RAM_ADDR(15'd0),
    .EXT_RAM_BYTE_EN(4'h0), .EXT_RAM_WDATA(32'd0), .EXT_RAM_RDATA(),
    .HRESP_EXT(hresp), .HREADY_OUT_EXT(hready_out), .HRDATA_EXT(hrdata),
    .HTRANS_EXT(htrans), .HADDR_EXT(haddr), .HWRITE_EXT(hwrite),
    .HSEL_EXT(hsel), .HWDATA_EXT(hwdata), .HSIZE_EXT(hsize),
    .HREADY_IN_EXT(hready_in),
    .HRESP_EXTM(), .HREADY_OUT_EXTM(), .HRDATA_EXTM(),
    .HTRANS_EXTM(2'b00), .HADDR_EXTM(32'd0), .HWRITE_EXTM(1'b0), .HSEL_EXTM(1'b0),
    .HWDATA_EXTM(32'd0), .HSIZE_EXTM(3'd0), .HREADY_IN_EXTM(1'b1),
    .HBURSTM(3'b000), .HPROTM(4'h0),
    .FLASH_SCK(flashCk), .FLASH_CS_n(flashCs),
    .FLASH_IO0_SI(flash_d0_out), .FLASH_IO1_SO(), .FLASH_IO2_WPn(), .FLASH_IO3_HOLDn(),
    .FLASH_IO0_SI_i(flashD0), .FLASH_IO1_SO_i(flashD1),
    .FLASH_IO2_WPn_i(1'b1), .FLASH_IO3_HOLDn_i(1'b1),
    .FLASH_SI_OE(f_si_oe), .FLASH_SO_OE(f_so_oe),
    .WPn_IO2_OE(f_wpn_oe), .HOLDn_IO3_OE(f_holdn_oe),
    .GPIO0_I(8'h00), .GPIO1_I(8'h00), .GPIO2_I(8'h00),
    .GPIO0_O(gpio0_o), .GPIO1_O(gpio1_o), .GPIO2_O(gpio2_o),
    .nGPEN0(ngpen0), .nGPEN1(ngpen1), .nGPEN2(ngpen2)
  );

  // ---------------- AHB-Lite slave (1 wait state) ----------------
  localparam [31:0] ID = 32'h4148_4231;   // "AHB1"

  reg [31:0] scratch = 32'h1234_5678;
  reg [31:0] led_r = 32'd0;
  reg [31:0] counter = 32'd0;
  always @(posedge clk100) counter <= counter + 1'b1;

  reg        pending = 1'b0;
  reg        wr_q = 1'b0;
  reg [7:0]  addr_q = 8'd0;
  reg [31:0] hrdata_r = 32'd0;
  reg        hready = 1'b1;

  wire sel = hsel && htrans[1] && hready;

  always @(posedge clk100) begin
    if (sel) begin
      pending <= 1'b1;
      wr_q    <= hwrite;
      addr_q  <= haddr[7:0];
      hready  <= 1'b0;
    end else if (pending) begin
      pending <= 1'b0;
      hready  <= 1'b1;
      if (wr_q) begin
        case (addr_q[7:2])
          6'h01: scratch <= hwdata;
          6'h03: led_r   <= hwdata;
          default: ;
        endcase
      end else begin
        case (addr_q[7:2])
          6'h00: hrdata_r <= ID;
          6'h01: hrdata_r <= scratch;
          6'h02: hrdata_r <= counter;
          6'h03: hrdata_r <= led_r;
          default: hrdata_r <= 32'hDEAD_BEEF;
        endcase
      end
    end
  end

  assign hrdata     = hrdata_r;
  assign hready_out = hready;
  assign hresp      = 2'b00;

  assign led = led_r[0];

endmodule
