# Tested programming interfaces

The ESP32-S3 CMSIS-DAP JTAG and Pico CMSIS-DAP SWD paths were exercised in this workspace.
The vendor AGM download-cable path is documented as the vendor's supported flow but was not
hardware-tested here. Other cables and tool paths were tried and are deliberately omitted.

## 1. FPGA configuration over JTAG

### 1.1 Vendor AGM USB download cable (`af --prg`) — vendor path, not hardware-tested here

The archived vendor documentation calls it the "download cable" / "downloader cable"; no
precise product name appears in the docs. It is the cable used by the `af` tool's own USB
driver (not an Altera USB-Blaster).

```sh
# volatile configuration (SRAM)
af --prg design_sram.prg

# SPI-flash image at offset 0
af --prg design_master.prg
```

MCU images use a script generated at the image offset, for example:

```sh
af -x 'load_architect -no_work -no_route -type AG16KL144A 1 1 1000 1000;
       generate_programming_file {app.img} -offset 393216 -prg {app_mcu.prg}'
af --prg app_mcu.prg
```

**Status:** no official AGM cable was connected during this workspace's verification runs.
The `Usb driver connected on device 0` line observed earlier came from a non-AGM probe and is
not evidence for this cable. Treat this section as the vendor-supported path, not a measured
result.

### 1.2 ESP32-S3 + esp-usb-bridge (CMSIS-DAP JTAG)

An ESP32-S3 Super Mini running the esp-usb-bridge firmware, rebuilt in CMSIS-DAP mode with
JTAG enabled. This is the working JTAG probe for the FPGA configuration port.

Firmware changes from the stock bridge:

- `CONFIG_DEBUG_PROBE_IFACE_SWD=y` (CMSIS-DAP USB interface instead of the vendor
  `esp_usb_jtag` protocol).
- `DAP_config.h`: `#define DAP_JTAG 1`, `DAP_DEFAULT_PORT 2U`.
- `debug_gpio.c`: compile both the JTAG and SWD pin-init blocks so `PORT_JTAG_SETUP` works
  in the CMSIS-DAP build.
- JTAG pins: TDI=8, TDO=9, TCK=10, TMS=11.
- Flash with `idf.py -p /dev/ttyACM0 flash`; the bridge's magic baud (1200) returns it to
  the ROM USB-Serial-JTAG download port.

Host side (OpenOCD with the CMSIS-DAP driver). The tested build is
**v0.12.0-esp32-20251215**; its init/scan_chain and SVF playback work. A field log from the
older **20240318** build showed `error submitting USB read: Input/Output Error` followed by
`CMSIS-DAP command CMD_INFO failed` after a failed large TCL run; that was not reproduced as
a build-specific failure. Use the tested build for reproducibility, and reset/replug the
bridge if CMD_INFO appears:

```sh
openocd -f openocd_dap_jtag.cfg \
  -c "init" -c "source design_sram.tcl" -c "shutdown"
```

`openocd_dap_jtag.cfg` is init-only (no `init`/`svf` inside):

```tcl
adapter driver cmsis-dap
cmsis-dap vid_pid 0x303a 0x1002
transport select jtag
adapter speed 30000
jtag newtap agm tap -irlen 10 -expected-id 0x01000011
```

Convert the af programming script to TCL first:

```sh
python3 tools/prg2tcl.py design_sram.prg design_sram.tcl
python3 tools/prg2tcl.py design_master.prg design_master.tcl
```

**Use SVF for multi-Mbit configuration.** The `prg2tcl` + `source` path is for small command
sequences; a 4.4 Mbit single `drscan` did not finish within 130 s on the tested build. The
SVF player is the correct path and completed the blink image in 6.2 s:

```sh
# add -svf to the bitgen sram line in af_run.tcl, then run af --batch
openocd -f openocd_dap_jtag.cfg \
  -c "init" -c "svf design_sram.svf" -c "shutdown"
```

If the adapter reports `CMD_INFO failed` or USB I/O errors, reset/replug the bridge and use
the tested OpenOCD build above. Do not wrap a large configuration in a short (20 s) timeout.

Verified:

- IDCODE `0x01000011`, IR length 10.
- 4.4 Mbit configuration scans and 2.1 Mbit readbacks.
- 269 KB master image flashed with 0 errors at 30 MHz.
- `3f7` reconfiguration; the header-selected image still requires a cold boot.

Do **not** use the stock `esp_usb_jtag` vendor interface for this flow: that driver rejects
`RUNTEST` and cannot stream the large configuration scan.

## 2. MCU debug over SWD (CMSIS-DAP)

### Raspberry Pi Debugprobe (CMSIS-DAP, SWD)

The SWD-only Debugprobe firmware on a Pico. Wiring used here: SWCLK = AGM pin 105,
SWDIO = AGM pin 106, common ground.

```sh
openocd -f tools/openocd_pico_swd.cfg -c "init" -c "halt" -c "reg pc" -c "shutdown"
```

`openocd_pico_swd.cfg` is init-only and creates the SWD DAP, a `cortex_m` target, and
exposes GDB on 3333:

```tcl
adapter driver cmsis-dap
cmsis-dap vid_pid 0x2e8a 0x000c
transport select swd
adapter speed 100
swd newdap agm m3
dap create agm.dap -chain-position agm.m3
target create agm.cpu cortex_m -dap agm.dap
```

Verified:

- SWD DPIDR `0x2BA01477`, Cortex-M3 r2p0.
- `reset halt`, `reg pc`, `mdw phys` of SRAM vectors and fabric registers
  (`0x1FFF0000`, `0x60000000`), halt/resume.

The ESP32-S3 bridge was **not** validated as a CMSIS-DAP SWD probe; its CMSIS-DAP interface
returned a wrong-class/CMD_INFO error in this setup, so it is not listed as a working option.

## 3. Tested matrix

| Target | Interface | Probe / cable | Tool | Status |
|---|---|---|---|---|
| FPGA configuration | JTAG | Vendor AGM USB download cable | `af --prg` | vendor path; not hardware-tested here |
| FPGA configuration | JTAG | ESP32-S3 esp-usb-bridge, CMSIS-DAP JTAG | OpenOCD `cmsis-dap` + `prg2tcl` | verified |
| MCU debug | SWD | Raspberry Pi Debugprobe, CMSIS-DAP | OpenOCD `cmsis-dap` | verified |

Excluded because they did not work cleanly in this setup: FT232H/urjtag, OpenOCD's FTDI
path, the ESP32-S3 `esp_usb_jtag` vendor protocol for large scans, and the ESP32-S3
CMSIS-DAP SWD mode.
