# IRQ mapping — AG10KL144H hard Cortex-M3

Measured on the AG10KL144H board (hard `alta_mcu_m3`, 50 MHz fabric/MCU clock) during the
2026-12 peripheral-mapping experiments. This complements the vendor-declared list in
the vendor-declared list and replaces guesses with
per-line evidence.

## Method

- Test bitstream `fpga_mcu_blink/mcu_gpio_test.v`: MCU + AHB register bank (`0x60000000`),
  fabric-driven GPIO inputs (`0x60000010`), UART TX edge capture, UART TX→RX loopback.
- Firmware (`mcu_fw/test_irq.c`, `mcu_fw/test_gpio.c`) installs a common handler that records
  `IPSR` and clears the source, then triggers each peripheral.
- DMA/watchdog/FlashSPI lines were triggered from the halted core through the SWD AHB-AP
  (Pico probe) by configuring the peripheral and reading `NVIC_ISPR0` (`0xE000E200`).
- NVIC pending bits are set even when the line is disabled, so `ISPR0` is the routing oracle;
  handler `IPSR` values were used where the firmware ran.

## Map

| IRQ | Source | Evidence | Notes |
|---:|---|---|---|
| 0 | DMAC combined | TC → `ISPR` bit 0; error → bit 0 | both TC and error assert the combined line |
| 1 | — | never observed | no declared source |
| 2 | — | never observed | no declared source |
| 3 | — | never observed | no declared source |
| 4 | Timer0 (SP804) | handler `IPSR=0x14` | periodic 32-bit counter, 500,000 load |
| 5 | Timer1 (SP804) | handler `IPSR=0x15` | same |
| 6 | Watchdog (SP805) | `RIS=1`, `MIS=1`, `ISPR` bit 6 | `INTEN` only, `RESEN=0`; no reset issued |
| 7 | DMA terminal count (`DINTC`) | TC → `ISPR` bit 7 | separate from the combined line |
| 8 | DMA error (`DINTE`) | error → `ISPR` bit 8 | separate from the combined line |
| 9 | GPIO2 | handler `IPSR=0x19` | fabric drove GPIO2 input bit 0 |
| 10 | UART (PL011) | TX interrupt → `ISPR` bit 10 | `IMSC.TXIM=0x20`, DR write |
| 11 | GPIO0 | handler `IPSR=0x1B` | fabric drove GPIO0 input bit 0 |
| 12 | GPIO1 | handler `IPSR=0x1C` | fabric drove GPIO1 input bit 0 |
| 13 | FlashSPI completion | 1-byte SPI read → `ISPR` bit 13 | `SPCR.INT_EN=1`, `SPI_DONE=1` |

Vector entry = `VTOR + 4*(16 + IRQ)`; handler addresses must carry the Thumb bit.

## NVIC priority width

Writing `0xFF` to `NVIC_IPR[4]` and `NVIC_IPR[10]` (`0xE000E400+IRQ`) reads back **`0xE0`**;
writing `0x00` reads `0x00`. Three priority bits are implemented (top bits), not the four
claimed by the vendor SDK's `__NVIC_PRIO_BITS`.

## Trigger details

- **DMA (0/7/8):** channel 0 M2M transfer with TC interrupt → bits 0 and 7; an invalid
  destination transfer with error interrupt → bits 0 and 8. `IntTCClear`/`IntErrClr` are at
  `0x40000008`/`0x40000010`; `0x4000000C` is read-only `IntErrorStatus`.
- **Watchdog (6):** unlock `0x400150C0=0x1ACCE551`, `Load=0x100000`, `Control=0x1`
  (`INTEN`, no `RESEN`), wait; `RIS`/`MIS` bit 0 and `ISPR` bit 6 set.
- **FlashSPI (13):** three-phase single-SPI read (`0x03`, 3 address bytes, RX), `SPCR` with
  `INT_EN`; `SPCR` reads `0x00108022` (`DONE=1`) and `ISPR` bit 13 sets.
- **GPIO (9/11/12):** PL061 edge interrupt on a fabric-driven input; the GPIO output→input
  loopback inside the MCU did **not** trigger edges, so the inputs were driven by an AHB
  register (`0x60000010`) instead.

## Caveats

- The UART line was verified by NVIC pending, not by a handler; the earlier firmware test
  failed for an unrelated sequencing reason.
- IRQ1–3 and 14+ are absent from the SDK enum and were never observed pending. Gaps do not
  prove unimplemented sources.
- Watchdog routing was tested with the reset output disabled; the reset path is separate.
- FlashSPI was tested with a read transaction only; write/erase IRQ behavior is not covered.

## Artifacts

- Bitstream: `fpga_mcu_blink/mcu_gpio_test.v`
- Firmware: `mcu_fw/test_irq.c`, `mcu_fw/test_gpio.c`
- SWD session/config: `tools/openocd_pico_swd.cfg`
- Results are read from SRAM `0x1FFF0800` (magic `0x54455354` for IRQ tests, `0x4750494F`
  for GPIO).
