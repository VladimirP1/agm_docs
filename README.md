# AGM AG10KL144H / AG16KL144A FPGA + Cortex-M3 workspace

Hardware-verification and bring-up workspace for the AGM `AG10KL144H` die, targeted through
the larger `AG16KL144A` fabric with Quartus Prime and Supra. It contains:

- Measured device facts: IRQ map, DMA requestor map, clocks, NVIC priority width, boot-ROM
  behavior, remote-update path, PLL configurations.
- Example RTL: fabric blink, MCU blink with an AHB register bank, PLL-clocked MCU, remote
  A/B update images.
- Firmware: bare-metal Cortex-M3 startup/linker, UART driver, bootloader host codec.
- Self-contained guides in `doc/` plus the vendor and ARM PDFs in `doc/vendor/`.

It is not a vendor SDK or a production board support package. The examples target the
AG10KL144H board used during the measurements; pin numbers are AGM package pins.

## Repository layout

| Path | Contents |
|---|---|
| `doc/` | device and flow guides; `doc/vendor/` holds vendor/ARM reference PDFs |
| `fpga_blink/` | minimal fabric-only blink, 50 MHz, LED on pin 144 |
| `fpga_mcu_blink/` | hard Cortex-M3 + AHB LED register bank (`0x60000000`) |
| `mcu_fw/` | bare-metal firmware for the MCU blink and peripheral experiments |
| `pll_verify/` | MCU clocked from a generated PLL (50 → 100 MHz) |
| `pll_fw/` | firmware for the PLL example |
| `ruip_verify/` | remote-update A/B images (`altremote_update` → `alta_remote`) |
| `tools/` | `prg2tcl.py`, `svfplay.py`, OpenOCD configs, experiment scripts |
| `doc/rom_uart.py` | host implementation of the boot-ROM UART protocol |

Generated files (`.qsf`, `.qpf`, `af_*.tcl`, netlists, bitstreams, `.img`, `.elf`, playback
TCL, generated PLL wrapper/IP, build directories) are ignored; regenerate them with the
commands below.

## Prerequisites

- **Supra 2026.06.b0** (the `af` flow, arch library, pin maps).
- **Quartus Prime 22.1 Standard** with Cyclone IV E support; the reference device is
  `EP4CE15F23C8`.
- **Python 3** for host tools; `pyserial` for `doc/rom_uart.py` CLI.
- **arm-none-eabi-gcc** for MCU firmware.
- **OpenOCD 0.12+** with the `cmsis-dap` driver for JTAG/SWD (tested ESP32-S3 bridge build:
  `v0.12.0-esp32-20251215`; the 20240318 build fails `CMD_INFO` on large scans), or the AGM
  download cable for `af --prg`.
- Optional: `pyftdi` for `tools/svfplay.py` over FT232H.

The flow does not assume fixed install paths. Point it at your copies:

```sh
export SUPRA_HOME=/path/to/Supra-2026.06.b0
export QUARTUS_BIN=/path/to/quartus/bin
export PATH="$SUPRA_HOME/bin:$QUARTUS_BIN:$PATH"
export LD_LIBRARY_PATH="$SUPRA_HOME/syslib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LC_ALL=C
```

Check:

```sh
af --version          # or: "$SUPRA_HOME/bin/af" -x 'help'
quartus_sh --version
```

## Quickstart: fabric blink

The example is 50 MHz on package pin 23, LED on pin 144, toggling at 1 Hz.

```sh
cd fpga_blink
af --setup --design blink --device AG16KL144A --verilog blink.v --ve blink.ve
af --prepare --quartus_dir . --device AG16KL144A --ve blink.ve

# vendor template bug: af_ip.tcl is called with an empty project argument
sed -i 's|-t af_ip.tcl $::quartus(project)|-t af_ip.tcl [lindex $quartus(args) 0]|' \
    af_prepare.tcl

quartus_sh -t af_prepare.tcl blink
af --batch --mode QUARTUS --seed 888
```

Outputs: `blink.bin`, `blink_sram.prg` (volatile configuration), `blink_master.prg`
(SPI-flash image). Check the Supra timing in the batch log and `alta_db/`; the route, not the
Cyclone reference fit, is the timing authority.

Program over the AGM cable:

```sh
af --prg blink_sram.prg
```

Or convert the script and use any CMSIS-DAP JTAG probe:

```sh
python3 ../tools/prg2tcl.py blink_sram.prg blink_sram.tcl
openocd -f ../tools/openocd_dap_jtag.cfg \
  -c "init" -c "source blink_sram.tcl" -c "shutdown"
```

`tools/openocd_dap_jtag.cfg` is init-only and targets the ESP32-S3 CMSIS-DAP bridge; adapt
`vid_pid` for your probe. Use the tested esp32 OpenOCD build
`v0.12.0-esp32-20251215`. For multi-Mbit configuration use the SVF path
(`-c "svf design_sram.svf"`), not `source`-ing the generated TCL; the TCL path can take
minutes or hang. See `doc/ag16kl144a-quartus-flow.md` for pin reservations, remote-update
IP, and programming details.

## Programming interfaces (tested)

- **FPGA JTAG**: the vendor AGM USB download cable via `af --prg ...` (vendor path; not
  hardware-tested in this workspace), or an ESP32-S3 running esp-usb-bridge in CMSIS-DAP
  JTAG mode (OpenOCD `cmsis-dap`, 30 MHz, `prg2tcl` playback; verified).
- **MCU SWD**: Raspberry Pi Debugprobe (CMSIS-DAP) with `tools/openocd_pico_swd.cfg`.

Only these paths were verified; see `doc/programming-interfaces.md` for wiring, firmware
configuration, and commands.

## MCU example (hard Cortex-M3)

The FPGA side instantiates `alta_mcu_m3` with `FLASH_BIAS=0x060000`, `CLK_FREQ=50`, an AHB
register bank at `0x60000000`, UART on pins 32 (or 34), SWD on 105/106, and the SPI flash on
6/8/12/13.

```sh
cd fpga_mcu_blink
af --setup --design mcu_blink --device AG16KL144A \
    --verilog mcu_blink.v --ip mcu.ip --ve mcu_blink.ve
af --prepare --quartus_dir . --device AG16KL144A --ve mcu_blink.ve
sed -i 's|-t af_ip.tcl $::quartus(project)|-t af_ip.tcl [lindex $quartus(args) 0]|' af_prepare.tcl

# release the configuration pins used by the MCU flash interface
for r in RESERVE_ASDO_AFTER_CONFIGURATION RESERVE_FLASH_NCE_AFTER_CONFIGURATION \
         RESERVE_DATA1_AFTER_CONFIGURATION RESERVE_DCLK_AFTER_CONFIGURATION \
         RESERVE_DATA0_AFTER_CONFIGURATION; do
  echo "set_global_assignment -name $r \"USE AS REGULAR IO\"" >> mcu_blink.qsf
done

quartus_sh -t af_prepare.tcl mcu_blink
af --batch --mode QUARTUS --seed 888
```

Firmware:

```sh
cd ../mcu_fw
arm-none-eabi-gcc -mcpu=cortex-m3 -mthumb -O2 -ffreestanding -nostdlib \
  -Wl,--gc-sections -T ram.ld reset.S startup.c main.c mcu_uart.c -o mcu_blink.elf
arm-none-eabi-objcopy -O binary mcu_blink.elf mcu_blink.bin
python3 pack_image.py mcu_blink.bin mcu_blink.img
```

The MCU image is flashed at `0x60000`; generate its programming script with
`generate_programming_file ... -offset 393216` and convert it with `tools/prg2tcl.py`.
Alternatively set `BOOT_DELAY=1` and use the ROM UART loader (`doc/boot-rom.md`,
`doc/rom_uart.py`).

## PLL example

Generate the PLL wrapper/IP, then build the PLL-clocked MCU:

```sh
cd pll_verify
af -x 'generate_pll {pll1} -pll_type {PLLVE} -input_freq {50} \
       -output_freqs {{100}} -fb_mode {EXT FEEDBACK} \
       -output_phases {{0}} -output_duties {{50}}'
# then follow the same af --setup/--prepare/quartus/--batch sequence,
# passing: --verilog pll_mcu.v pll1.v --ip pll1.ip pll_mcu.ip
```

`pll1.v`/`pll1.ip` are generated and not tracked. See `doc/pll-generation.md` for divider
math, lock/reset wiring, and the verified 50 → 100 MHz result.

## Remote update example

`ruip_verify/` builds image A (`ruip_a.v`, `altremote_update`) and image B (`top_b.v`,
`ru_img.v`), merges them with a `FF 55` boot header at `0x0E`/`0x80000`, and programs the
merged image to flash. See `doc/remote-update.md` for the merge command, the header patch,
the controller sequence, and the verified cold-boot A→B transition.

## Device guides

| Document | Topic |
|---|---|
| `doc/ag16kl144a-quartus-flow.md` | Quartus 22.1 + Supra build flow, pin reservations, IP, programming |
| `doc/cortex-m3-mcu.md` | core identity, memory, peripherals, firmware, AHB slave, SWD |
| `doc/memory-map.md` | address map, SRAM aliases, remap, `EXT_RAM` |
| `doc/boot-rom.md` | boot decision, flash image format, UART loader protocol + codec |
| `doc/irq-mapping.md` | measured IRQ lines and NVIC priority width |
| `doc/dma-request-mapping.md` | PL080 requestor IDs and flow-control encodings |
| `doc/pll-generation.md` | `generate_pll`, divider math, lock/reset, verified 50→100 |
| `doc/remote-update.md` | A/B images, merge, flash, cold-boot transition |

Vendor and ARM PDFs, the vendor SDK headers, and the design guide are under `doc/vendor/`.

## Notes and limitations

- The measured board runs at 50 MHz on pin 23; UART on 34/33 and SWD on 105/106 are the
  wiring used by the examples. Adjust the `.ve` files for a different board.
- `AG16KL144A` is the build target; the die is AG10KL144H. The larger target exposes 16,624
  slices versus 11,120.
- `af --setup` must be re-run after changing the top module or IP list; `af --prepare` alone
  keeps the existing design name.
- The PLL generator only places `PLLVE` on this device/tool pair; `PLL`, `PLLX`, `PLLV`
  fault during placement.
- The boot ROM is unauthenticated; do not expose its UART loader to an untrusted peer.
- No commit includes generated bitstreams or images; rebuild them from the tracked sources.
