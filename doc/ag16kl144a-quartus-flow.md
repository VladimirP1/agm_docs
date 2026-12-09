# Building for AG16KL144A — Quartus migration mode

End-to-end build recipe for the AGM AG16KL144A (AG10KL144H die) using Quartus Prime
22.1 Standard as the synthesis/reference-fit front end and Supra 2026.06 for AGM placement,
routing, timing, and image generation. This is the flow used for the MCU blink, UART-boot,
and remote-update builds in this repository.

## 1. Toolchain

| Tool | Role |
|---|---|
| Quartus Prime 22.1std | synthesis, Cyclone IV E reference fit, EDA netlist export |
| Supra 2026.06.b0 (`af`, `af_run.tcl`, `af_batch.tcl`) | AGM mapper, P&R, timing, bitstream |
| `arm-none-eabi-gcc` | MCU firmware (separate; see `cortex-m3-mcu.md`) |
| OpenOCD + CMSIS-DAP probe | JTAG/SWD programming and debug |

```sh
S=${SUPRA_HOME:-/path/to/Supra-2026.06.b0}
export PATH="$S/bin:$HOME/intelFPGA/22.1std/quartus/bin:$PATH"
export LD_LIBRARY_PATH="$S/syslib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LC_ALL=C
```

Use the absolute `openocd` from the ESP-IDF tool set for the ESP32-S3 CMSIS-DAP bridge; a
Quartus-provided `openocd` may shadow it and lack the `cmsis-dap` driver.

## 2. Inputs

| File | Purpose |
|---|---|
| `design.v` | Verilog top and submodules |
| `design.ve` | AGM package pin numbers: `<port> PIN_<n>` |
| `design.sdc` | clocks and I/O timing (`create_clock -period ...`) |
| `mcu.ip` | hard-block IP description (`alta_mcu_m3`, PLL, etc.) |
| optional `.tdf`/IP | e.g. `altremote_update` |

`AG16KL144A` is the larger-fabric target: 16,624 placed slices versus 11,120 for the
`AG10KL144H` compatibility target. It uses the EP4CE15F23C8 Cyclone IV E reference device;
the hard MCU/PLL partitions are restored by Supra.

## 3. Project setup and Quartus compile

```sh
af --setup --design design --device AG16KL144A \
    --verilog design.v [more.v] [--ip mcu.ip] --ve design.ve

af --prepare --quartus_dir . --device AG16KL144A --ve design.ve

# Vendor template bug: af_ip.tcl is called with an empty project argument.
sed -i 's|-t af_ip.tcl $::quartus(project)|-t af_ip.tcl [lindex $quartus(args) 0]|' \
    af_prepare.tcl

quartus_sh -t af_prepare.tcl design
```

`af --prepare` applies the VE pin numbers through `etc/AG16KL144A.pinmap` (AGM pin → Cyclone
ball), writes `design.qsf`, and produces `simulation/modelsim/design.vo` after the Quartus
compile. `af --setup` must be re-run after changing the top module or IP list; `af --prepare`
alone keeps the existing design name.

### Flash pins as application I/O

If the MCU/application drives the SPI configuration flash on package pins 6/8/12/13, the
Cyclone reference reserves them. Append:

```tcl
set_global_assignment -name RESERVE_ASDO_AFTER_CONFIGURATION "USE AS REGULAR IO"
set_global_assignment -name RESERVE_FLASH_NCE_AFTER_CONFIGURATION "USE AS REGULAR IO"
set_global_assignment -name RESERVE_DATA1_AFTER_CONFIGURATION "USE AS REGULAR IO"
set_global_assignment -name RESERVE_DCLK_AFTER_CONFIGURATION "USE AS REGULAR IO"
set_global_assignment -name RESERVE_DATA0_AFTER_CONFIGURATION "USE AS REGULAR IO"
```

DATA1 must be released in addition to ASDO; otherwise the combined pad stays reserved.

### Remote-update IP

For `altremote_update`, reference the TDF at the Quartus library path so the clearbox
generator loads:

```tcl
set_global_assignment -name AHDL_FILE \
    /home/user/intelFPGA/22.1std/quartus/libraries/megafunctions/altremote_update.tdf
```

Instantiate with `in_data_width=24`, `out_data_width=29`. Supra maps the generated
`cycloneive_rublock` to `alta_remote`; confirm the routed netlist contains
`alta_remote` (`u_ip|auto_generated|sd4`).

## 4. AGM migration and bitstream

```sh
af --batch --mode QUARTUS --seed 888
```

Outputs: `design.bin`, `design_master.bin`, `design_master.prg`, `design_sram.prg`,
`design_routed.v`, and reports under `alta_db/`. The batch reads `design.vo` and
`design.sdc`. Use `--retry`, `--seed`, and `af_batch.tcl` P&R controls only when the timing
gate rejects a route.

Timing evidence is the Supra route, not the Cyclone reference fit:

```sh
grep -E "Worst setup|Worst  hold" <batch log>
grep -E "Slack" alta_db/setup_summary.rpt alta_db/hold_summary.rpt
```

All constrained clocks and CDC pairs must be present and positive. A passing compile with a
missing clock is not a pass.

## 5. Programming

Vendor cable path: `af --prg design_sram.prg` for SRAM or `af --prg design_master.prg` for
the flash image (reported working; not hardware-tested in this workspace).

For the ESP32-S3 CMSIS-DAP probe, generate an SVF by adding `-svf` to the `bitgen sram` line
in `af_run.tcl` before `af --batch`, then use OpenOCD's SVF player:

```sh
openocd -f openocd_dap_jtag.cfg \
  -c "init" -c "svf design_sram.svf" -c "shutdown"
```

SPI-flash and MCU page scripts are page-sized; convert and `source` them:

```sh
python3 tools/prg2tcl.py design_master.prg design_master.tcl
openocd -f openocd_dap_jtag.cfg \
  -c "init" -c "source design_master.tcl" -c "shutdown"
```

- SRAM configuration = SVF playback.
- Master script = SPI-flash image at offset 0 (TCL page script).
- MCU images use a separate script at offset `0x60000` (see `boot-rom.md`).
- `3f7` reconfigures from flash but does not replace a cold boot when testing a
  header-selected image.

## 6. Common pitfalls

| Symptom | Cause / fix |
|---|---|
| `Error (23031)` in `af_prepare.tcl` | `af_ip.tcl` called with empty project argument; apply the sed fix |
| Pins ignored on AG10KL144H | missing pinmap; AG16KL144A ships one |
| Config pins reserved | add the `RESERVE_*` assignments |
| M9K not inferred | set `ram_style="block"`/`ramstyle="M9K"` on the memory |
| MCU IP not applied | `.ip` instance name must match the Verilog instance |
| PLL/IP error | keep `in_data_width`/`out_data_width` and parameter widths exact |
| Timing gate fails | read `alta_db/setup_summary.rpt`; do not add blanket CDC false paths |

## 7. Verified builds

| Design | Result |
|---|---|
| MCU blink (50 MHz, pins 23/144, flash 6/8/12/13) | Quartus 0 errors; Supra worst setup 12.165 ns vs 20 ns; 269,730-byte master |
| UART-boot MCU (BOOT_DELAY=1, UART 34/33) | built and flashed; ROM loader handshake verified |
| Remote-update A/B (50 MHz, `altremote_update`) | both images built; `alta_remote` in routed A; merged 795,312-byte boot image; cold boot A→B verified |
