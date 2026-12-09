# PL080 DMA requestor mapping — AG10KL144H hard Cortex-M3

Measured on the AG10KL144H board (hard `alta_mcu_m3`, 50 MHz) during the 2026-12
peripheral-mapping experiments. The DMAC is a PL080-class controller at `0x40000000`;
request lines are selected by the channel configuration fields, not by channel index.

## Register model used

| Register | Offset | Notes |
|---|---:|---|
| `IntStatus` | `0x000` | RO, masked combined status |
| `IntTCStatus` | `0x004` | RO |
| `IntTCClear` | `0x008` | WO, write channel bitmask (use `0xFF`) |
| `IntErrorStatus` | `0x00C` | **RO** — not the error-clear register |
| `IntErrClr` | `0x010` | WO, write channel bitmask (use `0xFF`) |
| `RawIntTCStatus` | `0x014` | RO |
| `RawIntErrorStatus` | `0x018` | RO |
| `EnbldChns` | `0x01C` | RO |
| `SoftBReq`/`SoftSReq`/`SoftLBReq`/`SoftLSReq` | `0x020`/`0x024`/`0x028`/`0x02C` | software requests |
| `Configuration` | `0x030` | global `E` (bit 0); write 1, readback verified |
| `DMACCxSrcAddr` | `0x100 + 0x20*x` | |
| `DMACCxDestAddr` | `0x104 + 0x20*x` | |
| `DMACCxLLI` | `0x108 + 0x20*x` | 0 = end |
| `DMACCxControl` | `0x10C + 0x20*x` | transfer size, widths, SI/DI, I |
| `DMACCxConfiguration` | `0x110 + 0x20*x` | `E[0]`, `SrcPeripheral[4:1]`, `DestPeripheral[9:6]`, `FlowCntrl[13:11]`, `ITC[15]` |

`FlowCntrl`: 1 = memory→peripheral (DMAC), 5 = memory→peripheral (peripheral),
2 = peripheral→memory (DMAC), 6 = peripheral→memory (peripheral). Flow 2/6 are **P2M only**
and cannot feed a TX peripheral; flow 1/5 are **M2P only**.

## Map

| Requestor | Peripheral | Direction | Flow | Configuration |
|---:|---|---|---|---|
| 0 | UART TX | M2P | 2 | `DestPeripheral=0` |
| 1 | UART RX | P2M | 2 | `SrcPeripheral=1` |
| 2 | FlashSPI TX | M2P | 5 (SDK) or 1 | `DestPeripheral=2` |
| 3 | FlashSPI RX | P2M | 2 (test) / 6 (ROM, SDK) | `SrcPeripheral=3` |
| 4–15 | — | — | — | no request observed |

## Evidence per requestor

### 0 — UART TX
- M2P from SRAM `0x1FFF0900` (`41 42 43 44`) to UART DR `0x40017000`, flow 2,
  `DestPeripheral=0`.
- UART TX→RX loopback in the fabric: the RX FIFO returned exactly `41 42 43 44`.
- `DMACR.TXDMAE` (`0x40017048` bit 1) gates the request: `DMACR=0` → no TC, RX FIFO empty;
  `DMACR=2` → TC=1 and data received.
- IDs 1–15 produced no transfer.

### 1 — UART RX
- P2M from UART DR to SRAM `0x1FFF0904`, flow 2, `SrcPeripheral=1`.
- CPU-sent `41 42 43 44` looped back into the RX FIFO; destination became `0x44434241`.
- IDs 0 and 2–15 produced no transfer.
- **Correction:** the first P2M sweep wrote the ID to `DestPeripheral[9:6]`, which the
  PL080 ignores for a memory destination, so every iteration tested `SrcPeripheral=0`.
  That run did not test requestors 1–15 and its "not routed" conclusion was retracted.
  The corrected run uses `SrcPeripheral[4:1]` (`id << 1`).

### 2 — FlashSPI TX
- M2P from SRAM `0xAABBCCDD/0x11223344` to `PHASE_DATA[2]` `0x40018038`, flow 5,
  `DestPeripheral=2`; the SPI final phase was TX with `USE_DMA`.
- Only ID 2 completed the SPI (`SPI_DONE=1`, `SPI_ERROR=0`, Control exhausted) and
  `PHASE_DATA[2]` held the source word `0x11223344`. IDs 0/3 left the SPI stuck.
- Flow 1 also completes the same feed; flow 5 is the SDK path. Flow 2 is P2M and invalid
  for TX, so the earlier flow-2 "failures" were direction errors.
- The request is **level-asserted while the FlashSPI is configured/active**: an idle
  channel can move data without a new `SPI_START` once the controller has been used.
  After a fresh FlashSPI reset/release (and before configuration) the request does not
  assert. This is why the TX requestor ID rests on the ID-2-only completion plus the
  reset/configure gating and the SDK prior, not on an "idle = no request" negative.
- SDK prior: `DMAMemory2PeriFlash()` uses `DestPeripheral=2`, `SrcPeripheral=2`, flow 5,
  `Control` with SI, 32-bit widths, burst 1.

### 3 — FlashSPI RX
- P2M from `PHASE_DATA[2]` `0x40018038` to SRAM, `SrcPeripheral=3`, flow 2.
- 4-byte flash read at address 0 returned `0x55550000` — the known first word of
  `fpga_mcu_blink/mcu_blink_master.bin` (`55 55 00 00`); address `0x100` returned
  `0x216DA8E5` (`21 6D A8 E5`).
- Controls: with the FlashSPI idle, ID 3 produced no TC; ID 0 did (independent requestor).
- Soft-request control: writing `PHASE_DATA[2]=0xCAFEBABE`, arming ID 3 and asserting
  `SoftSReq` bit 3 moved `0xCAFEBABE` to memory, proving the channel/requestor decode.
- ROM/SDK prior: the boot ROM and `DMAPeri2MemoryFlash()` use `SrcPeripheral=3`, flow 6.
  Flow 2 also worked in the test; flow 6 is the vendor path.

## Test method

- Test bitstream `fpga_mcu_blink/mcu_gpio_test.v` (MCU, AHB registers, UART loopback and TX
  capture).
- Core halted at ROM; registers poked through the SWD AHB-AP (Pico probe, 100 kHz).
- Before each sweep: `DMACConfiguration(0x30)=1` and readback; disable channels 0 and 1;
  wait for `EnbldChns` to clear; clear TC/error via `0x08`/`0x10` with `0xFF`.
- After each transfer: read `RawIntTCStatus`, `RawIntErrorStatus`, `EnbldChns`, the channel
  `Control` remaining count, the destination word, and the peripheral status
  (`FR`/`SPCR`/`PHASE_DATA`).
- Positive controls: software request (`SoftBReq`/`SoftSReq`) and the UART loopback data.

Scripts:

| Script | Purpose |
|---|---|
| `tools/m2p_data.tcl` | UART TX requestor sweep with data verification |
| `tools/m2p_gate2.tcl` | TXDMAE gating (DMACR 0 vs 2) |
| `tools/p2m_fixed.tcl` | corrected UART RX sweep (`SrcPeripheral=id<<1`, flows 2/6) |
| `tools/flash_dma_fixed.tcl` | corrected FlashSPI RX (flash word match, idle control, soft request) |
| `tools/flash_tx_fixed.tcl` | corrected FlashSPI TX (flow 5/1, global E, channel reclaim, reset gating) |
| `tools/flash_tx_reset.tcl` | FlashSPI reset gating of the TX request |

## Caveats

- Requestors 4–15 were never observed; they may be tied off or reserved.
- FlashSPI TX is level-asserted while the controller is active, so an idle-channel test is
  not a valid negative for that line.
- FlashSPI TX was verified with a read command plus a dummy final TX phase; a real page
  program was not issued.
- The FlashSPI RX requestor was mapped with flow 2; the ROM uses flow 6. Both are P2M; the
  vendor path is flow 6.
- The PL080 ID3 advertises 16 requestors, but the integration only exposes the UART and
  FlashSPI lines by evidence.
