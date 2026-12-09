# Programming interfaces

The ESP32-S3 CMSIS-DAP JTAG and Pico CMSIS-DAP SWD paths were verified in this workspace.
The AGM USB download-cable path is the vendor-supported flow (reported working; no AGM cable
was connected during this workspace's verification runs).

## 1. AGM USB download cable (`af --prg`) — vendor path

The vendor's USB download cable, used by the `af` tool's own USB driver. The archived vendor
docs call it the "download cable" / "downloader cable"; no precise product name is given.
Status: vendor-supported path, reported working, not hardware-tested in this workspace.

```sh
# volatile SRAM configuration
af --prg design_sram.prg

# SPI-flash image at offset 0
af --prg design_master.prg
```

MCU images use a script generated at the image offset:

```sh
af -x 'load_architect -no_work -no_route -type AG16KL144A 1 1 1000 1000;
       generate_programming_file {app.img} -offset 393216 -prg {app_mcu.prg}'
af --prg app_mcu.prg
```

## 2. FPGA configuration over JTAG — ESP32-S3 CMSIS-DAP

An ESP32-S3 Super Mini running esp-usb-bridge in CMSIS-DAP JTAG mode.

### Firmware

Build the bridge with:

- `CONFIG_DEBUG_PROBE_IFACE_SWD=y` — CMSIS-DAP USB interface (not the vendor
  `esp_usb_jtag` protocol).
- `DAP_config.h`: `#define DAP_JTAG 1`, `DAP_DEFAULT_PORT 2U`.
- `debug_gpio.c`: compile both the JTAG and SWD pin-init blocks so `PORT_JTAG_SETUP` runs in
  the CMSIS-DAP build.
- JTAG pins: TDI=8, TDO=9, TCK=10, TMS=11.

Flash with `idf.py -p /dev/ttyACM0 flash`. The bridge's magic baud (1200) returns it to the
ROM USB-Serial-JTAG download port.

### OpenOCD

Tested build: **v0.12.0-esp32-20251215**. The config is init-only:

```tcl
adapter driver cmsis-dap
cmsis-dap vid_pid 0x303a 0x1002
transport select jtag
adapter speed 30000
jtag newtap agm tap -irlen 10 -expected-id 0x01000011
```

```sh
openocd -f tools/openocd_dap_jtag.cfg -c "init" -c "scan_chain" -c "shutdown"
```

Verified: IDCODE `0x01000011`, IR length 10.

### SRAM configuration — use SVF

The SVF player is the working path for the multi-Mbit configuration scan. Generate the SVF
by adding `-svf` to the `bitgen sram` line in `af_run.tcl`, then run `af --batch`:

```sh
openocd -f tools/openocd_dap_jtag.cfg \
  -c "init" -c "svf design_sram.svf" -c "shutdown"
```

Verified: blink image programmed in **6.2 s, 0 errors** (“svf file programmed successfully”).

Do not `source` a converted TCL for the SRAM configuration: a 4.4 Mbit single `drscan` did not
finish within 130 s on the same build. The TCL path is for the page-sized flash scripts below.

### SPI flash / MCU images

`prg2tcl.py` converts the page-based flash scripts and those complete normally:

```sh
python3 tools/prg2tcl.py design_master.prg design_master.tcl
python3 tools/prg2tcl.py app_mcu.prg app_mcu.tcl
openocd -f tools/openocd_dap_jtag.cfg \
  -c "init" -c "source design_master.tcl" -c "shutdown"
```

Verified: 269 KB master image and 795 KB remote A/B image flashed with 0 errors.

If OpenOCD reports `CMD_INFO failed` or USB I/O errors, reset/replug the bridge and retry.

## 3. MCU debug over SWD — Pico Debugprobe (CMSIS-DAP)

Raspberry Pi Debugprobe firmware on a Pico; SWCLK = AGM pin 105, SWDIO = pin 106.

```tcl
adapter driver cmsis-dap
cmsis-dap vid_pid 0x2e8a 0x000c
transport select swd
adapter speed 100
swd newdap agm m3
dap create agm.dap -chain-position agm.m3
target create agm.cpu cortex_m -dap agm.dap
```

```sh
openocd -f tools/openocd_pico_swd.cfg -c "init" -c "halt" -c "reg pc" -c "shutdown"
```

Verified: SWD DPIDR `0x2BA01477`, Cortex-M3 r2p0, `reset halt`, register reads, and `mdw
phys` of SRAM vectors and fabric registers.

## Tested matrix

| Target | Interface | Probe | Path |
|---|---|---|---|
| FPGA configuration | JTAG | AGM USB download cable | `af --prg` (vendor path) |
| FPGA configuration (SRAM) | JTAG | ESP32-S3 CMSIS-DAP | `svf design_sram.svf` |
| FPGA/MCU flash | JTAG | ESP32-S3 CMSIS-DAP | `prg2tcl` page script |
| MCU debug | SWD | Pico Debugprobe CMSIS-DAP | `openocd_pico_swd.cfg` |
