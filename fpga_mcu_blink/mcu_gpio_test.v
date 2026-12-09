// MCU-based blink: hard Cortex-M3 (EXT master) -> AHB-Lite LED register.
// Firmware boots from SPI flash at 0x060000 and toggles the LED register.
module mcu_gpio_test(
  input  wire clk,        // 50 MHz board clock
  output wire led,
  output wire uartTx,     // 115200 debug UART
  input  wire swclk,
  inout  wire swdio,
  output wire flashCs,
  output wire flashCk,
  inout  wire flashD0,
  input  wire flashD1
);

  reg [15:0] por = 16'd0;
  always @(posedge clk) if (por != 16'hFFFF) por <= por + 1'b1;
  wire por_done = (por == 16'hFFFF);
  reg  cpu_rst_n = 1'b0;
  always @(posedge clk) if (por_done) cpu_rst_n <= 1'b1;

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
    .CLK(clk), .POR_n(cpu_rst_n), .EXT_CPU_RST_n(cpu_rst_n),
    .JTRST_n(1'b1), .JTCK(swclk), .JTDI(1'b1), .JTMS(swdio), .JTDO(),
    .SWDO(swdo), .SWDOEN(swdoen),
    .UART_RXD(uartTx), .UART_CTS_n(1'b0), .UART_TXD(uartTx), .UART_RTS_n(),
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
    .GPIO0_I(gpio_drive[7:0]), .GPIO1_I(gpio_drive[15:8]), .GPIO2_I(gpio_drive[23:16]),
    .GPIO0_O(gpio0_o), .GPIO1_O(gpio1_o), .GPIO2_O(gpio2_o),
    .nGPEN0(ngpen0), .nGPEN1(ngpen1), .nGPEN2(ngpen2)
  );

  // ---------------- AHB-Lite slave (1 wait state) ----------------
  localparam [31:0] ID = 32'h4148_4231;   // "AHB1"

  reg [31:0] scratch = 32'h1234_5678;
  reg [23:0] gpio_drive = 24'd0;
  reg [31:0] led_r = 32'd0;
  reg [31:0] counter = 32'd0;
  always @(posedge clk) counter <= counter + 1'b1;

  reg        clear_pulse = 1'b0;
  reg        uart_tx_q = 1'b0;
  reg [31:0] tx_edge_ts = 32'd0;
  reg [31:0] tx_edge_cnt = 32'd0;
  reg [31:0] tx_delta = 32'd0;
  always @(posedge clk) begin
    if (clear_pulse) begin
      tx_edge_cnt <= 32'd0;
      tx_delta    <= 32'd0;
      tx_edge_ts  <= counter;
    end else begin
      uart_tx_q <= uartTx;
      if (uartTx && !uart_tx_q) begin
        tx_delta    <= counter - tx_edge_ts;
        tx_edge_ts  <= counter;
        tx_edge_cnt <= tx_edge_cnt + 1'b1;
      end
    end
  end

  reg        pending = 1'b0;
  reg        wr_q = 1'b0;
  reg [7:0]  addr_q = 8'd0;
  reg [31:0] hrdata_r = 32'd0;
  reg        hready = 1'b1;

  wire sel = hsel && htrans[1] && hready;

  always @(posedge clk) begin
    clear_pulse <= 1'b0;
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
          6'h04: gpio_drive <= hwdata[23:0];
          6'h08: clear_pulse <= 1'b1;
          default: ;
        endcase
      end else begin
        case (addr_q[7:2])
          6'h00: hrdata_r <= ID;
          6'h01: hrdata_r <= scratch;
          6'h02: hrdata_r <= counter;
          6'h03: hrdata_r <= led_r;
          6'h04: hrdata_r <= gpio_drive;
          6'h05: hrdata_r <= tx_edge_ts;
          6'h06: hrdata_r <= tx_edge_cnt;
          6'h07: hrdata_r <= tx_delta;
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
