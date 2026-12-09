# Memory map and remap — AG10KL144H hard Cortex-M3

CPU/system byte addresses for the hard `alta_mcu_m3` integration, with the fabric window and
the SYSCTL remap contract. Evidence classes follow the manual conventions:
`[VENDOR]` supplied AGM documentation, `[OBSERVED]` this board, `[INFERENCE]` derived,
`[UNKNOWN]` not established.

## Basic map

| Start | End | Size | Target | Notes |
|---|---|---|---:|---|
| `0x00000000` | `0x00003FFF` | 16 KiB | Boot ROM | CPU IBUS/DBUS view depends on `REMAP` |
| `0x1FFE0000` | `0x1FFFFFFF` | 128 KiB | MCU SRAM | main window; fabric direct port uses the same storage |
| `0x20000000` | `0x2000FFFF` | 64 KiB | SRAM alias | alias of the **upper** half `0x1FFF0000..0x1FFFFFFF` |
| `0x40000000` | `0x40000FFF` | 4 KiB | DMAC (PL080) | |
| `0x40010000` | `0x40010FFF` | 4 KiB | Timer0 (SP804) | |
| `0x40011000` | `0x40011FFF` | 4 KiB | Timer1 (SP804) | |
| `0x40012000` | `0x40012FFF` | 4 KiB | GPIO0 (PL061) | |
| `0x40013000` | `0x40013FFF` | 4 KiB | GPIO1 (PL061) | |
| `0x40014000` | `0x40014FFF` | 4 KiB | GPIO2 (PL061) | |
| `0x40015000` | `0x40015FFF` | 4 KiB | Watchdog (SP805) | |
| `0x40016000` | `0x40016FFF` | 4 KiB | System controller | `EXTAHBEN`, `REMAPPER`, reset requests |
| `0x40017000` | `0x40017FFF` | 4 KiB | UART (PL011) | |
| `0x40018000` | `0x40018FFF` | 4 KiB | FlashSPI | |
| `0x60000000` | `0x9FFFFFFF` | 1 GiB | Fabric `EXT` window | MCU AHB master → fabric slave |

`0xE0000000` is the Cortex-M3 private peripheral region (NVIC/SCB/SysTick), separate from the
AGM APB map. Unimplemented offsets and holes are `[UNKNOWN]`; do not rely on zero reads or a
particular fault.

## SRAM aliases

`[VENDOR]` There are 128 KiB of SRAM, not 128 KiB plus a separate 64 KiB bank:

```text
CPU address 0x20000000 + x  ==  SRAM 0x1FFF0000 + x   (0 <= x < 0x10000)
```

- `0x1FFE0000..0x1FFFDFFF` is reachable only through the main window.
- `0x1FFF0000..0x1FFFFFFF` is reachable through both the main window and the
  `0x20000000..0x2000FFFF` alias.
- Both aliases address the same storage; overlapping buffers are still overlapping.

`[OBSERVED]` The ROM image loader uses `0x1FFF0000` for code/vectors and `0x1FFFE000` as the
stack top; the captured ROM's initial SP is `0x1FFFE638`.

## Remap

`[VENDOR]` SYSCTL `REMAPPER` at `0x40016014`, bit 0, remaps **CPU IBUS/DBUS accesses only**
inside `0x00000000..0x1FFFFFFF`.

| `REMAP` | ROM | SRAM | Upper alias |
|---:|---|---|---|
| 0 | `0x00000000..0x00003FFF` | `0x1FFE0000..0x1FFFFFFF` | `0x20000000..0x2000FFFF` |
| 1 | not CPU-accessible | `0x00000000..0x0001FFFF` | outside the remapped code region |

Consequences:

- CPU SBUS, DMA, and the fabric AHB master always use the basic (physical) map; a fabric
  loader must write vectors at physical `0x1FFE0000`, not at CPU `0x00000000`.
- `REMAP=1` moves SRAM to zero; the manual does not promise a second alias at the old
  physical code address.
- Changing the mapping under executing code requires a controlled transition: execute from
  an unaffected address, use barriers, and keep interrupts disabled until the vector mapping
  settles.
- Bits 31:8 of `REMAPPER` carry the flash data base (24-bit byte offset), associated with
  `FLASH_BIAS`; preserve unrelated bits when toggling bit 0.

`[OBSERVED]` The boot ROM runs with `REMAP=0` and flash-boots the application from the
`FLASH_BIAS` offset; the flash image header destination selects the vector base for the
handoff.

`[UNKNOWN]` Reset value/retention of `REMAPPER`, the exact behavior of `REMAP=1` when code is
executing from the remapped region, and holes/alias behavior beyond the documented rows.

## Fabric `EXT` window

`[VENDOR]` The MCU's `EXT` AHB master window spans `0x60000000..0x9FFFFFFF`. The register
layout inside the window is defined by the fabric design, not by the MCU integration; there
is no fixed device-level register bank at `0x60000000`.

`[UNKNOWN]` Response to unmapped fabric offsets, wait-state behavior, and fabric contention
with the MCU SRAM port.

## Direct fabric SRAM port (`EXT_RAM`)

`[VENDOR]/[RTL]` `EXT_RAM_ADDR` is a **15-bit word index**, not a byte offset:

```text
physical_byte = 0x1FFE0000 + 4 * EXT_RAM_ADDR
EXT_RAM_ADDR  = (physical_byte - 0x1FFE0000) / 4
```

| `EXT_RAM_ADDR` | Physical word | Upper alias |
|---:|---|---|
| `0x0000` | `0x1FFE0000` | none |
| `0x3FFF` | `0x1FFEFFFC` | none |
| `0x4000` | `0x1FFF0000` | `0x20000000` |
| `0x7FFF` | `0x1FFFFFFC` | `0x2000FFFC` |

The high address bit selects the upper 64 KiB half. The port has no ready/ack handshake;
ownership, collision policy and publication order are software responsibilities.

## Verification notes

- `[OBSERVED]` With an application loaded at `0x1FFF0000`, SWD reads of that address return
  `1FFFE000 1FFF00C1 1FFF00E5 1FFF00E5` (SP, reset, NMI, HardFault).
- The remap bit itself was not toggled in a running experiment; the remap table is the
  vendor contract, not a measurement.
- `[UNKNOWN]` SRAM arbitration/collision semantics between CPU, DMA and the fabric port.
