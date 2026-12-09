# Remote FPGA update — AG10KL144H / AG16KL144A

Remote update reloads the FPGA configuration from an address in external SPI flash. It is
independent of the Cortex-M3 boot ROM and of MCU reset. This guide covers the working
`altremote_update` → AGM `alta_remote` path, the flash image layout, the build/merge/program
steps, and the controller sequence.

## 1. Flash layout

A two-image boot image places a 14-byte header at flash 0 and the configuration payloads at
fixed addresses:

```text
0x000000  FF 55 00 00 0E 08 00 00 00 00 00 00 00 00   header
0x00000E  image A (primary/factory)                    raw per-design .bin
0x080000  image B (update target)                      raw per-design .bin
```

| Header bytes | Meaning |
|---|---|
| `0x00–0x01` | `FF 55` enables the boot header (generated `55 55` must be patched) |
| `0x02–0x04` | BE24 address of image A (`0x00000E`) |
| `0x05–0x07` | BE24 address of image B (`0x080000`) |
| `0x08–0x0D` | legacy selector slots, zero |

Sizes are not stored in the header; keep A and B within their regions. The verified 50 MHz build produced A = 268,009 bytes, B = 271,045 bytes, and a
795,333-byte merged image, byte-exact in placement.

## 2. Image A: remote-update controller

Image A contains the `altremote_update` frontend driving the AGM `alta_remote` hard block. A
minimal controller (`ruip_a.v` in `ruip_verify/`) does:

1. Hold IP reset, wait for configuration/clock stabilization (~25,000,000 clocks,
   0.5 s at 50 MHz).
2. Write parameter `001` (`usr_defaddr_en`) = 1, wait for `busy` rise then fall.
3. Write parameter `100` (`Flash_Start_address`) = `24'h080000`, wait rise/fall.
4. Read the current value (source `11`), emit diagnostic bytes.
5. Pulse `reconfig` for ~500,000 clocks (10 ms at 50 MHz), then retry after ~10,000,000
   clocks if the reload does not take.

The frontend is a Quartus megafunction. Reference the TDF from the Quartus library so the
clearbox generator loads:

```tcl
set_global_assignment -name AHDL_FILE \
    /home/user/intelFPGA/22.1std/quartus/libraries/megafunctions/altremote_update.tdf
```

The generated Cyclone IV E variant has `in_data_width=24`, `out_data_width=29`. Supra maps
the frontend's `cycloneive_rublock` to `alta_remote`; the routed netlist must contain
`alta_remote` (verified: `u_ip|auto_generated|sd4`).

Build (50 MHz, UART on pin 34):

```sh
af --setup --design ruip_a --device AG16KL144A --verilog ruip_a.v --ve ruip_a.ve
af --prepare --quartus_dir . --device AG16KL144A --ve ruip_a.ve
# patch af_prepare.tcl's af_ip.tcl argument, append the AHDL_FILE assignment
quartus_sh -t af_prepare.tcl ruip_a
af --batch --mode QUARTUS --seed 888          # -> ruip_a.bin
```

## 3. Image B

Any independent design can be image B. The verification marker design sends `0x5A` on the
UART every 100 ms at 50 MHz (`top_b.v` + `ru_img.v`). It must use the same clock and UART pins
as A for observation.

## 4. Merge

```sh
af -x 'load_architect -no_work -no_route -type AG16KL144A 1 1 1000 1000;
       generate_binary -master boot.bin \
         -inputs {ruip_a.bin top_b.bin} -address {0 0x80000}'
```

`generate_binary` writes `55 55` in the header even with `-warm_boot`; patch the first two
bytes to `FF 55` **before** generating the programming file:

```python
d = bytearray(open('boot.bin','rb').read())
d[0], d[1] = 0xFF, 0x55
open('boot.bin','wb').write(d)
```

Verify `boot.bin[0x0E:0x0E+len(A)] == A` and `boot.bin[0x80000:0x80000+len(B)] == B`.
In this work the header read `ff 55 00 00 0e 08 00 00 00 00 00 00 00 00` and both placements
matched.

## 5. Program the flash

```sh
af -x 'load_architect -no_work -no_route -type AG16KL144A 1 1 1000 1000;
       generate_programming_file {boot.bin} -prg {boot.prg}'
python3 tools/prg2tcl.py boot.prg boot_flash.tcl
openocd -f openocd_dap_jtag.cfg \
  -c "init" -c "source boot_flash.tcl" -c "shutdown"
```

The generated script erases and programs flash offset 0 with the merged image. On the P25Q16
the 795,333-byte image programmed with 0 errors. The script's flash operations use the
FPGA configuration engine, independent of the MCU ROM.

## 6. Boot and remote transition

- A **cold boot** (power cycle) makes the configuration engine read the `FF 55` header at 0
  and load image A from `0x00000E`.
- A runs: heartbeat `0xA5` (six bytes observed), diagnostic readback `00 00`, then the
  controller writes mode/address and pulses `reconfig`.
- The FPGA reloads from `0x080000`; image B runs and sends `0x5A` every 100 ms (110 bytes
  observed in the same capture).

The recorded acceptance sequence is `A5` bytes, a short diagnostic readback, then a sustained
`5A` stream. The transition proves the fabric reloaded from the B address, not merely that
the old UART stopped.

## 7. Verification status in this work

Verified:

- Both images build with Quartus 22.1 + Supra 2026.06 (AG16KL144A); the routed A netlist
  contains `alta_remote`.
- Merge placement and header patch are byte-exact; A and B are at `0x0E` and `0x80000`.
- The merged image programs the P25Q16 with zero errors.

Cold-boot A→B transition (verified):

- Board powered off, UART monitored at 115200 on pin 34, power restored; a 15 s capture
  recorded **118 bytes**: `0xA5` ×6, `0x00 0x00`, then `0x5A` ×110.
- `0xA5` is image A's heartbeat; the two zero bytes are A's diagnostic readback; `0x5A` is
  image B. This directly shows the configuration engine loaded A from `0x00000E`, A's
  controller wrote the B address and pulsed `reconfig`, and B ran from `0x080000`.
- An earlier 1800-byte `0x5A`-only capture was a B-only window after the switch; it was not
  evidence of A execution. The power-on capture resolves the A phase.
- A separate SRAM-configured A instance did not switch to B within 30 s; that is an SRAM/
  state observation, not the cold-boot path.

Status summary: build, merge, flash, cold boot, A execution, and the A→B remote transition
are all verified on this board.

## 8. Safety and limits

- No authentication, image validation, or automatic rollback in this path. B must preserve a
  valid A and the header; a bad B can leave the board without a working configuration.
- The header stores addresses, not lengths; calculate erase windows from the actual image
  sizes and the flash's erase geometry.
- The remote address must be four-byte aligned for direct-address mode.
- `reconfig` is ignored while `busy`; require busy rise and fall for each parameter write
  before authorizing the reload.
- Clock must be ≤50 MHz (50 MHz used here; the 24 MHz variant is the historical reference).
  The controller's delays are implementation
  choices, not vendor minimums.
- A JTAG `3f7` is not a substitute for a cold boot when testing the header-selected image.
