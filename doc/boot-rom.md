# Boot ROM user guide — AG10KL144H hard Cortex-M3

How the mask ROM at `0x00000000` decides between flash boot and the UART loader, how the
`alta_mcu_m3` instance parameters change that decision, and how to drive the UART protocol.
Based on the preserved 16 KiB dump (MD5 `f955677832a82e35a0c1369809aba495`, reset `0xAF`,
main `0x9AC`, initial SP `0x1FFFE638`) and the recorded board exchanges. Other mask
revisions may differ.

## 1. Instance parameters

| Parameter | Width | Effect |
|---|---:|---|
| `FLASH_BIAS` | 24 bits | Byte offset of the MCU image header in SPI flash. The ROM derives its flash-base variable from SYSCTL `REMAPPER` (`(value >> 8) & 0xFFFFF000`), so boot-base selection is 4 KiB granular. With `FLASH_BIAS=0x060000`, a recorded `REMAPPER` read is `0x06000010` and the derived base is `0x060000`. |
| `CLK_FREQ` | 8 bits | Actual MCU clock in MHz, published at SYSCTL `0x40016000[31:24]`. The ROM reads it after enabling `EXTAHBEN` and uses it for the UART divisor. Zero selects the ROM's internal 80 MHz fallback. It must match the real `CLK`; the ROM does not measure the clock. |
| `BOOT_DELAY` | 1 bit | Passed to `M3_SYS_TOP` and associated with SYSCTL bit 23, the boot-path selector. `0` selects flash boot; `1` selects the UART-upgrade path. CPU and SWD writes to bit 23 do not change it in the recorded tests; the IP configuration does. Treat the reset value as configuration-dependent, not a universal zero. |

Example `.ip`:

```text
IP mcu
  TYPE : alta_mcu_m3;
  PARAMETER
    FLASH_BIAS : 24'h060000 BITS;
    CLK_FREQ   : 8'hC8      BITS;   /* 200 MHz */
    BOOT_DELAY : 1'b0       BITS;
  END_PARAMETER
END_IP
```

At `CLK_FREQ=0xC8`, `BOOT_DELAY=1`, the ROM configures the UART for 115200 8N1 with
`IBRD=108`, `FBRD=32`, `LCR_H=0x60`, `CR=0x301`; `0x40016000` then reads `0xC8800001`.

## 2. Boot decision

1. Reset starts with `REMAP=0`: the CPU sees the ROM at `0x00000000`, SRAM at
   `0x1FFE0000..0x1FFFFFFF`.
2. ROM main enables `EXTAHBEN` (`0x40016000` bit 0), derives the flash base and clock,
   initializes the UART and FlashSPI, and reads the flash JEDEC ID.
3. It tests SYSCTL bit 23:
   - **Clear → flash boot.** Read the header at the flash base and copy the payload; if this
     path returns, the ROM parks at `0xA3A`. There is **no UART fallback**.
   - **Set → UART upgrade.** The ROM sends `0x55`, waits for `0xAA` in a bounded polling
     window (about 400,000 iterations), and repeats the window until acknowledged. This is
     not a three-attempt timeout; it waits indefinitely in bounded windows. About 20 ms
     between probes was recorded at the tested clock, not specified for all clocks.

## 3. Flash boot image

At flash base `F` (= `FLASH_BIAS` as derived above):

| Offset | Size | Byte order | Meaning |
|---:|---:|---|---|
| `0x00` | 4 | big-endian | Payload length `L`; the ROM only checks `L <= 0x20000`. |
| `0x04` | 4 | big-endian | SRAM copy destination **and application vector-table base `V`**. |
| `0x08..0xFF` | 248 | — | Unused by the observed boot routine. |
| `0x100` | `L` | payload-defined | Copied to `V` in blocks of at most 256 bytes. ARM vector words are little-endian. |

Handoff: the ROM loads MSP from `[V]` and the reset vector from `[V+4]`, then executes the
reset vector (Thumb bit required). It does **not** branch to `V` itself, and `V` is not a
hardcoded base: the header destination is written into the ROM's vector-base variable.
The UART path uses a separate load-base variable; its default vector base remains
`0x1FFF0000`.

No validation is performed on destination bounds, initial SP, Thumb bit, overlap with ROM
workspace, or payload integrity. ROM globals start at `0x1FFFE000` (buffers at
`0x1FFFE020`/`0x1FFFE129`, stack near `0x1FFFE638`); a large copy can overwrite live ROM
state. Keep application payloads below `0x1FFFE000` and reserve stack separately.

## 4. UART loader

### 4.1 Handshake

After the ROM sends `0x55`, the host answers `0xAA` to enter the command parser. The
handshake has no CRC.

### 4.2 Framing and checksum

```text
FE CMD P3 P2 P1 P0 [PAYLOAD] CRC_H CRC_L FD
```

- Fixed commands are 9 bytes, including four parameter bytes even when unused.
- CMD1/CMD5 are `payload_length + 9` bytes; the parameter bytes are command-specific.
- CRC covers `FE` through the last parameter/payload byte; it excludes the CRC and `FD`.
- CRC is **CRC-16/MODBUS**: poly `0x8005` reflected (`0xA001`), init `0xFFFF`, reflected
  input/output, final XOR zero. The wire order is **high byte first**.
- Parameters are big-endian; payload ARM words remain little-endian.
- Payload may contain `FE`/`FD`; use the length, never scan for an early `FD`.
- Ordinary ACK: `FE (CMD|0x80) Q3 Q2 Q1 Q0 CRC_H CRC_L FD` (9 bytes). CMD8 is a stream
  exception; CMD7 has no ACK in this ROM.

### 4.3 Commands

`B` = ROM SRAM load base (initialized to zero; set it with CMD0), `F` = software flash base.

| CMD | Parameters / payload | Request | Action and ACK |
|---:|---|---:|---|
| 0 | `BE32(B)` | 9 | Set SRAM write base; ACK echoes `B`. Does not change the UART jump vector base. |
| 1 | `BE16(n), BE16(offset), payload[n]` | n+9 | Write to `B+offset`; ACK echoes `n`/`offset`. Vendor maximum `n=256`. |
| 2 | zeros | 9 | ACK zeros, then MSP/PC from the default vector pair at `0x1FFF0000`. Not an address-taking jump. The ACK can race with the loaded application reinitializing the UART; do not require it. |
| 3 | `BE32(F)` | 9 | Set software flash base; ACK echoes `F`. No erase. |
| 4 | `BE32(L)` | 9 | Erase sectors covering header+payload; ACK echoes `L`, **then** writes header `BE32(L),BE32(B)` at `F`. ACK is not proof the header write finished. The erase opcode is `0x20`; compatibility is flash-part dependent — the original EPCS4 ignored it, a P25Q16 erases correctly (see §7). |
| 5 | `u8(n mod 256), BE24(offset), payload[n]` | n+9 | Program at `F+0x100+offset`; `n=0` means 256; ACK echoes the parameter quartet. |
| 6 | `BE32(L)` | 9 | CRC of `L` payload bytes at `F+0x100`; ACK params `CRC_H,CRC_L,00,00`. |
| 7 | zeros | 9 | Empty dispatch case in this ROM: no flash run, no ACK. |
| 8 | `BE32(L)` | 9 | Stream `FE 88 payload[L] CRC_H CRC_L FD` from `F+0x100`; see the CRC defect below. |
| 9 | zeros | 9 | Read four bytes at `F`; ACK params are the stored big-endian length bytes. |

CMD4 sector count is `((L + 0x10FF) >> 12) & 0xFF`, effectively `ceil((L+0x100)/4096)` for
ordinary sizes. CMD8's stream CRC covers only `256 * floor((L-1)/256)` payload bytes and
omits the final block; do not use it as whole-payload integrity. CMD6 includes the final
block.

### 4.4 Host sequences

**SRAM execution**

1. Build a vector-bearing image for `0x1FFF0000` (initial SP, Thumb reset vector).
2. `CMD0 B=0x1FFF0000`.
3. Send `CMD1` chunks of at most 256 bytes with 16-bit relative offsets; verify each ACK.
4. Send `CMD2` only when ready to jump. Loading at another `B` does not redirect `CMD2`.

A recorded 116-byte load reached PC `0x1FFF0064` and returned `BOOTLOADER-OK`.

**Authorized flash update**

1. Confirm the flash partition plan and geometry.
2. `CMD0 B` = intended copy/vector base; `CMD3 F` = flash base.
3. `CMD4 L` to erase header+payload; wait for the header write after the ACK.
4. **Verify the erase:** read the payload region (`CMD8`) and require `0xFF` before
   programming. CMD4's `0x20` works on the P25Q16 but is ignored by parts that only
   implement block erase (the original EPCS4); for such parts pre-erase the 64 KiB block
   with `0xD8` (`tools/flash_erase_d8.tcl` over SWD/AP). `BootRom.flash_image()` performs
   the verification and raises if the region is not erased.
5. `CMD5` page-aligned chunks at offsets relative to payload start (`F+0x100`).
6. `CMD6 L` over the payload length; `CMD9` to read the stored length.
7. Restart through an established MCU reset path; CMD7 is not a working reboot here.

## 5. Safety and limitations

- No authentication, destination validation, or payload integrity checks in the flash path.
- Do not expose the UART loader to an untrusted peer.
- The parser is fragile: a wrong low CRC byte can loop in the comparison path, and the
  final `FD` is not explicitly validated after the expected length is collected. Hosts must
  send complete correct frames and enforce receive deadlines.
- CMD4 ACK precedes the header write; CMD7 is a no-op; CMD8's CRC is defective.
- Flash boot has no fallback to UART; a bad image parks the CPU.

## 6. Evidence

- Preserved 16 KiB ROM dump (MD5 `f955677832a82e35a0c1369809aba495`), disassembly and
  decompiler output.
- Recorded UART exchanges: CMD0–CMD2, a 116-byte load reaching PC `0x1FFF0064` and
  returning `BOOTLOADER-OK`.
- Vendor ROM command document (CMD0–CMD9).
- MCU manual: `doc/vendor/mcu-m3.pdf`; SYSCTL fields are in the clock/reset chapter.

## 7. Host implementation

`doc/rom_uart.py` is a self-contained host codec for this ROM:

| Function | Purpose |
|---|---|
| `rom_crc(data)` | CRC-16/MODBUS, init `0xFFFF`, reflected `0xA001` |
| `fixed_request(cmd, value)` | 9-byte CMD0/2/3/4/6/7/8/9 frame |
| `write_request(cmd, offset, payload)` | CMD1/CMD5 frame with page checks |
| `parse_ack(frame, cmd, expected)` | 9-byte ACK validation |
| `inspect_image(path)` / `pack_image(payload, base)` | 256-byte header handling and safety checks |
| `BootRom.load_sram(image, base, jump)` | CMD0 + CMD1 chunks (+ CMD2) |
| `BootRom.flash_image(image, flash_base)` | CMD3 + CMD4 + erase verification + CMD5 + CMD6 + CMD9 |
| `BootRom.wait_flash_length(length)` | handles CMD4's ACK-before-header-write ordering |
| `BootRom.cmd2(wait_ack=False)` | sends the jump; optionally parses the ACK |
| `BootRom.cmd8(length)` | reads the ROM stream (its CRC omits the final block) |

```sh
python3 doc/rom_uart.py inspect build/fw/app.img
python3 doc/rom_uart.py handshake --port /dev/ttyACM0
python3 doc/rom_uart.py load-sram --port /dev/ttyACM0 --image build/fw/app.img --jump
python3 doc/rom_uart.py flash --port /dev/ttyACM0 --image build/fw/app.img --flash-base 0x60000
```

`rom_crc(b"123456789")` is `0x4B37`; the recorded CMD0 ACK
`fe 80 1f ff 00 00 ff 23 fd` parses as CMD0 with parameters `1f ff 00 00`.
The codec performs no serial I/O unless a transport is supplied; `load_sram` and
`flash_image` are the only sequences that write to the target.

Hardware check (UART on FPGA pins 34/33, 115200 8N1):

- Handshake, CMD0 echo (`0x1FFF0000`), CMD1 chunks, and CMD2 jump: pass; the loaded image
  printed `MCU BLINK id=41484231`.
- CMD3, CMD6, CMD8, CMD9: pass (flash base set, payload CRC/stream/length read).
- CMD7: sent; no ACK, as documented.
- CMD4 is **flash-part dependent**, not ID-dependent. Its erase opcode is `0x20` (4 KiB).
  The original EPCS4 ignored it: a sector containing data stayed unchanged and CMD9 stayed
  `0` after the header write ANDed with old bytes. With the replacement **P25Q16**, CMD4
  erased correctly: after programming a pattern with CMD5, CMD4 returned `0x10`, CMD9 read
  `0x10`, and CMD8 read all `0xFF`.
- On the EPCS4, a **`0xD8` (64 KiB block erase)** was the working erase; on the P25Q16 the
  ROM's own `0x20` path works, so no pre-erase is needed. `BootRom.flash_image()` completed
  end-to-end on the P25Q16 and its CMD8 readback matched the payload byte-for-byte
  (`00e0ff1f0100ff1f0001020304050607`).
- CMD5: the ACK and page program work; on an erased page the data is exact, on an
  unerased page it is old AND new.

`cmd2()` defaults to not consuming an ACK because the loaded application may reinitialize
the UART; any ACK byte remains in the application stream.

