# Hard Cortex-M3 (`alta_mcu_m3`) — user guide

Integration guide for the hard ARM Cortex-M3 in the AG10KL144H / AG16KL144A die: core
identity, instance parameters, memory and peripherals, boot, firmware build, fabric AHB
interface, and SWD debugging. All addresses are byte addresses unless stated.

## 1. Core

| Attribute | Value |
|---|---|
| Core | Cortex-M3 r2p0, `CPUID=0x412FC230` |
| SWD DPIDR | `0x2BA01477` (read over a CMSIS-DAP probe) |
| Instruction set | ARMv7-M, Thumb/Thumb-2 |
| Cache / FPU | none |
| MPU | optional Cortex-M3 feature; not established on this die |
| NVIC priority bits | **3** (`IPR=0xFF` reads back `0xE0`) |
| Debug | SWD/JTAG; SWD uses pins 105 (SWCLK) / 106 (SWDIO) in this project |

## 2. Instance parameters

| Parameter | Width | Effect |
|---|---:|---|
| `FLASH_BIAS` | 24 | Byte offset of the MCU image header in SPI flash (`0x060000` in this project) |
| `CLK_FREQ` | 8 | Actual `CLK` in MHz, published at SYSCTL `[31:24]`; drives the ROM UART divisor |
| `BOOT_DELAY` | 1 | `0` = flash boot, `1` = UART-upgrade path (SYSCTL bit 23) |

`CLK_FREQ` must match the real clock; it does not divide `CLK`.

## 3. Clock

- `CLK` is a fabric input. This project runs the MCU and peripherals at **50 MHz**.
- Measured: Timer0, Timer1, and the UART clock are all 50 MHz (same as `CLK`).
- The ROM configures its UART from `CLK_FREQ`; a mismatched parameter gives a wrong baud.
- Peripheral PCLK/APB ratios are not separately documented; the measurements above are the
  board evidence.

## 4. Memory and remap

See `memory-map.md` for the full map. Essentials:

- 128 KiB SRAM at `0x1FFE0000–0x1FFFFFFF`; upper-half alias `0x20000000–0x2000FFFF`.
- ROM at `0x00000000–0x00003FFF`; `REMAP` (SYSCTL `0x40016014` bit 0) moves SRAM to zero.
- APB: DMAC `0x40000000`, Timer0 `0x40010000`, Timer1 `0x40011000`, GPIO0/1/2
  `0x40012000/13000/14000`, watchdog `0x40015000`, SYSCTL `0x40016000`, UART `0x40017000`,
  FlashSPI `0x40018000`.
- Fabric `EXT` window: `0x60000000–0x9FFFFFFF`.

## 5. Peripherals and interrupts

| Block | Base | IRQ | Notes |
|---|---|---:|---|
| DMAC (PL080-class) | `0x40000000` | 0, 7, 8 | 0 = combined; 7 = terminal count; 8 = error |
| Timer0 (SP804) | `0x40010000` | 4 | dual 16/32-bit counters |
| Timer1 (SP804) | `0x40011000` | 5 | |
| GPIO0 (PL061) | `0x40012000` | 11 | |
| GPIO1 (PL061) | `0x40013000` | 12 | |
| GPIO2 (PL061) | `0x40014000` | 9 | |
| Watchdog (SP805) | `0x40015000` | 6 | |
| UART (PL011) | `0x40017000` | 10 | 8N1, flow control |
| FlashSPI | `0x40018000` | 13 | completion interrupt |

DMA requestors measured: UART TX = 0, UART RX = 1, FlashSPI TX = 2, FlashSPI RX = 3.
See `irq-mapping.md` and `dma-request-mapping.md`.

## 6. Boot

See `boot-rom.md`. Summary:

- `BOOT_DELAY=0`: ROM reads the 256-byte header at `FLASH_BIAS`, copies the payload to the
  header destination, and jumps. No UART fallback.
- `BOOT_DELAY=1`: ROM sends `0x55` and enters the UART loader (framed `FE … FD`, CRC-16/
  MODBUS, CMD0–CMD9).
- MCU image: 256-byte header (big-endian length/destination) + payload; flash offset
  `0x60000` in this project.
- RAM-only iteration: halt the core over SWD, write the raw `.bin` to `0x1FFF0000`, set
  SP/PC, resume. This does not touch flash.

## 7. Firmware build

Minimal bare-metal layout:

| File | Purpose |
|---|---|
| `reset.S` | vector reset, MSP, `bl startup` |
| `startup.c` | vector table, BSS clear, VTOR, `main` |
| `ram.ld` | SRAM at `0x1FFF0000`, 56 KiB region, stack top `0x1FFFE000` |
| `main.c` | application |
| `pack_image.py` | 256-byte ROM header + payload → `.img` |

```sh
arm-none-eabi-gcc -mcpu=cortex-m3 -mthumb -O2 -ffreestanding -nostdlib \
  -Wl,--gc-sections -T ram.ld reset.S startup.c main.c -o app.elf
arm-none-eabi-objcopy -O binary app.elf app.bin
python3 pack_image.py app.bin app.img
```

Startup requirements:

- Initial SP `0x1FFFE000`, 8 KiB stack reserve; payload and BSS below it.
- Set VTOR before enabling interrupts; clear inherited SysTick/NVIC state.
- Enable the fabric `EXT` AHB window through SYSCTL bit 0 with a read-modify-write and
  barriers before touching `0x60000000`.
- Vector table entries are `VTOR + 4*(16+IRQ)`; handler addresses carry the Thumb bit.
- IRQ10 is the UART; the weak `UART_IRQHandler` may be overridden.

## 8. Fabric AHB slave (`EXT`) example

A one-wait-state AHB-Lite slave at `0x60000000`:

| Offset | Register |
|---:|---|
| `0x00` | ID (`0x41484231`) |
| `0x04` | scratch |
| `0x08` | free-running counter |
| `0x0C` | LED |
| `0x10` | GPIO input drive (test) |

Wiring notes:

- The MCU primitive's `HREADY_OUT_EXT` is an **input** to the MCU; drive it from the slave's
  `HREADYOUT`. `HREADY_IN_EXT` is an **output**; leave it unconnected. Driving both creates
  multiple drivers.
- Tie off unused `EXTM`, `EXT_RAM`, GPIO, UART and flash OE ports explicitly.
- Flash: `FLASH_SCK`/`FLASH_CS_n`/`FLASH_IO0_SI` are MCU outputs; `FLASH_IO1_SO` is an
  input; tie `IO2_WPn_i`/`IO3_HOLDn_i` high. `FLASH_IO0_SI_i` reads the same pad.
- SWD: `JTCK=SWCLK`, `JTMS=SWDIO`, with `swdio = SWDOEN ? SWDO : 1'bz`.
- GPIO interrupt test: the MCU's GPIO output→input loopback did not generate edges; drive
  `GPIOx_I` from a fabric register instead.

## 9. Debug over SWD

Pico Debugprobe (CMSIS-DAP, SWD only) at 100 kHz:

```sh
openocd -f openocd_pico_swd.cfg -c "init" -c "halt" -c "reg pc" -c "shutdown"
```

Config creates a `swd` DAP, `cortex_m` target, and exposes GDB on 3333. Memory reads use
`mdw phys <addr>` for SRAM/fabric addresses outside the default map. Verified reads:
`0x1FFF0000` vectors, `0x6000000C` LED register, `0x60000008` counter.

The ESP32-S3 bridge can also act as the JTAG probe for the FPGA configuration port, but the
MCU SWD is a separate two-wire port.

## 10. Verified values in this project

| Item | Value |
|---|---|
| Core | Cortex-M3 r2p0, CPUID `0x412FC230` |
| SWD DPIDR | `0x2BA01477` |
| NVIC priority bits | 3 |
| Timer0/Timer1 clock | 50 MHz |
| UART clock | 50 MHz |
| IRQ map | 0,4,5,6,7,8,9,10,11,12,13 measured |
| DMA requestors | TX 0, RX 1, FlashSPI TX 2, FlashSPI RX 3 |
| Firmware base | `0x1FFF0000`, SP `0x1FFFE000`, 8 KiB stack |
