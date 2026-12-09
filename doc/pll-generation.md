# PLL generation for AG16KL144A (Supra PLLVE)

How to generate, instantiate, constrain, and verify a PLL for the AG16KL144A / AG10KL144H
device with Supra 2026.06. The working primitive on this device/tool pair is **`alta_pllve`**.

## 1. Primitive support

| Generator type | Primitive | Result in Supra 2026.06 on this device |
|---|---|---|
| `PLLVE` | `alta_pllve` | places, routes, bitstreams, verified clock |
| `PLL` | `alta_pll` | null placement class; `af_run` faults |
| `PLLX` | `alta_pllx` | null placement class; faults |
| `PLLV` | `alta_pllv` | null placement class; faults |

The device-resource probe recognizes all four names, but recognition is not placement. Use
`PLLVE`. The generator type is `PLLVE`, **not** `alta_pllve`.

## 2. Generate the IP

Run in a fresh directory; the generator writes `pll1.v` and `pll1.ip`.

```sh
S=${SUPRA_HOME:-/path/to/Supra-2026.06.b0}
export LD_LIBRARY_PATH="$S/syslib"
export LC_ALL=C

"$S/bin/af" -x 'generate_pll {pll1} -pll_type {PLLVE} -input_freq {24} \
  -output_freqs {{150} {90}} -fb_mode {EXT FEEDBACK} \
  -output_phases {{0} {0}} -output_duties {{50} {50}}'
```

| Option | Meaning |
|---|---|
| `-input_freq` | Reference clock in MHz |
| `-output_freqs` | List of requested output frequencies (one per enabled output) |
| `-fb_mode {EXT FEEDBACK}` | External feedback through `clkfbout`→`clkfb`; the working mode |
| `-output_phases` | Per-output phase shift in degrees |
| `-output_duties` | Per-output duty cycle in percent |
| `-compensation_mode` | Optional; not used in the working recipe |
| `-use_diff_clkout0`, `-use_ext_clkout0` | Optional differential/external output |

Single-output example (24 → 200 MHz):

```sh
"$S/bin/af" -x 'generate_pll {pll1} -pll_type {PLLVE} -input_freq {24} \
  -output_freqs {{200}} -fb_mode {EXT FEEDBACK} \
  -output_phases {{0}} -output_duties {{50}}'
```

## 3. Generated divider math

The generated fields encode dividers as:

```text
N = CLKIN_HIGH  + CLKIN_LOW  + 2     (input divider, unless CLKIN_BYPASS)
M = CLKFB_HIGH  + CLKFB_LOW  + 2     (feedback multiplier)
C = CLKOUTn_HIGH + CLKOUTn_LOW + 2   (output divider, unless bypass)
fVCO = fIN * M / N
fOUTn = fVCO / C                     (VCO_POST_DIV = 0)
```

Recorded 24 → 200 MHz: `N=3`, `M=125`, `C=5`, `VCO_POST_DIV=0` → `fVCO=1000 MHz`,
`fOUT=200 MHz`. Recorded 24 → 150/90 MHz: one 900 MHz VCO divided by 6 and 10.

These equations describe the generated configuration; they are not an independent VCO
operating-range specification. Let the generator choose dividers.

## 4. Generated files

`pll1.v` is a wrapper instantiating `alta_pllve` with:

| Port | Direction | Use |
|---|---|---|
| `clkin` | in | Reference clock |
| `clkfb` | in | Feedback input; connect to `clkfbout` |
| `pfden` | in | PFD enable; tie 1 |
| `resetn` | in | Active-low PLL reset; drive from a live POR signal |
| `phasecounterselect[2:0]`, `phaseupdown`, `phasestep` | in | Dynamic phase control; tie 0 if unused |
| `scanclk`, `scanclkena`, `scandata`, `configupdate` | in | Scan/reconfiguration; tie 0 if unused |
| `clkout0..4` | out | Enabled outputs per `CLKDIVn_EN` |
| `clkfbout` | out | Feedback output |
| `lock` | out | PLL lock |
| `scandataout`, `scandone`, `phasedone` | out | Scan/phase status |

`pll1.ip` carries the programmed counters (`CLKIN_*`, `CLKFB_*`, `CLKOUTn_*`,
`CLKDIVn_EN`, `FEEDBACK_MODE=3'h4`, `FBDELAY_VAL`, `VCO_POST_DIV`). **Keep `.v` and `.ip`
paired**: the wrapper alone can place without the divider metadata, leaving an unconfigured
clock.

## 5. Instantiate

```verilog
wire fb, clk150, clk90, locked;

pll1 u_pll (
    .clkin(clk24), .clkfb(fb), .clkfbout(fb),
    .pfden(1'b1), .resetn(pll_resetn),
    .phasecounterselect(3'b000), .phaseupdown(1'b0), .phasestep(1'b0),
    .scanclk(1'b0), .scanclkena(1'b0), .scandata(1'b0), .configupdate(1'b0),
    .clkout0(clk150), .clkout1(clk90), .clkout2(), .clkout3(), .clkout4(),
    .lock(locked), .scandataout(), .scandone(), .phasedone()
);
```

- `clkfb` and `clkfbout` are tied together directly; do not connect `clkfb` to `clkout0`.
- `resetn` must be a live signal. A POR counter that holds reset for some clocks and then
  releases it avoids the vendor “Please use a live signal to reset PLL” error and gives
  deterministic lock behavior. Do not rely on a constant `resetn`.
- Hold downstream logic and the MCU in reset until `locked`, then release synchronously in
  the destination clock domain.
- Unused outputs are disabled by `CLKDIVn_EN=0`; tie their ports open.

## 6. Build integration (Quartus mode)

Pass the generated wrapper as RTL and the `.ip` through `--ip`:

```sh
af --setup --design design --device AG16KL144A \
    --verilog design.v pll1.v --ip pll1.ip [mcu.ip] --ve design.ve
```

The Quartus reference fit can place a PLL, but the final divider values and timing are
carried by the `.ip` and applied by Supra. The Supra route is the timing authority; the
Cyclone reference may report ignored PLL-pin constraints.

## 7. Constraints

```tcl
create_clock -name clk24 -period 41.667 [get_ports {clk24}]
derive_pll_clocks
# or explicit generated clocks:
create_generated_clock -name clk150 -source [get_ports {clk24}] -divide_by 1 [get_pins {u_pll|clkout0}]
create_generated_clock -name clk90  -source [get_ports {clk24}] -divide_by 1 [get_pins {u_pll|clkout1}]
```

Check the Supra reports under `alta_db/` for all generated clocks and positive setup/hold.
If the design crosses between PLL outputs and another clock domain, constrain the CDC pairs
explicitly; do not add blanket false paths.

## 8. Reset, lock, and MCU metadata

- The MCU's `CLK_FREQ` parameter and peripheral baud/timing must use the actual clock
  supplied to `mcu.io.CLK`, not the PLL request.
- If the MCU is clocked from `clkout0`, set `CLK_FREQ` to that frequency in MHz.
- Release the MCU reset only after `locked` and after the clock is stable.
- The PLL has no documented memory-mapped control register in the MCU aperture; configure it
  through the generated IP, not SYSCTL.

## 9. Verified configurations

| Input | Outputs | Result |
|---|---|---|
| 24 MHz | 200 MHz | placed/routed; measured fabric clock ≈200.42 MHz (recorded) |
| 24 MHz | 150 / 90 MHz | one 900 MHz VCO, /6 and /10; used for MCU/AHB 150 MHz and UART 90 MHz |
| 24 MHz | 150 / 75 MHz | earlier receiver build; 150 MHz MCU/writer, 75 MHz UART |
| **50 MHz** | **100 MHz** | **verified in this work**: generated `N=2, M=36, C=9`, VCO 900 MHz, fOUT 100 MHz |

The 50 MHz MCU/UART builds in this repository use the input clock directly (no PLL).

### Hardware verification (50 → 100 MHz)

- Generated with `-input_freq 50 -output_freqs {{100}} -fb_mode {EXT FEEDBACK}`; `pll1.ip`
  reports `CLKIN=0/0`, `CLKFB=0x11/0x11`, `CLKOUT0=0x03/0x04`, `VCO_POST_DIV=0`,
  `FEEDBACK_MODE=4`. That is `N=2`, `M=36`, `C=9`, `fVCO=900 MHz`, `fOUT=100 MHz`.
- Design: MCU clocked from `clkout0`, `CLK_FREQ=8'h64`, `BOOT_DELAY=1`, UART TX/RX on pins
  34/33; PLL `resetn` from a POR counter, `clkfb` tied to `clkfbout`, MCU reset held until
  `lock` plus a 100 MHz-domain POR.
- Supra constrained `u_pll|pll1|clkout0` at 100 MHz; setup +2.374 ns, hold +0.550 ns.
- The MCU ROM UART loader handshook at **115200** (its divisor is derived from
  `CLK_FREQ=100`), and the firmware built with the 100 MHz UART divisor printed
  `PLL100 OK` at 115200. A 50 MHz or 200 MHz PLL output would have produced 57600 or 230400
  baud instead.
- The generated `.v` and `.ip` were passed together (`--verilog pll1.v --ip pll1.ip`); the
  design was SRAM-configured over JTAG.

This verifies the PLLVE generator, divider math, `.ip` pairing, feedback wiring, live reset,
lock-gated release, and the 100 MHz clock on silicon. The other PLL types were not re-tested;
the earlier placement failures for `PLL`/`PLLX`/`PLLV` stand as the tool/device evidence.

## 10. Pitfalls

| Symptom | Cause |
|---|---|
| `Failed to find PLL cell alta_pll` | use `-pll_type PLLVE`, not the primitive name |
| PLL places but clock is wrong | `.ip` not passed to `--ip` |
| `af_run` faults during PLL placement | `PLL`/`PLLX`/`PLLV` used instead of `PLLVE` |
| “Please use a live signal to reset PLL” | constant `resetn`; drive a POR/live reset |
| Lock never asserts | `pfden` low, feedback not connected, or wrong input frequency |
| Clock constraint missing | add `create_clock`/`derive_pll_clocks`; check `alta_db/` |
| Dynamic phase/scan behavior | not characterized; tie off unless separately verified |
