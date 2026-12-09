#!/usr/bin/env python3
"""Host codec for the AGM hard-Cortex-M3 boot ROM UART loader.

Implements the ROM protocol without vendor dependencies:

  * 0x55/0xAA handshake
  * CRC-16/MODBUS frames (poly 0xA001, init 0xFFFF, high byte first)
  * fixed commands CMD0/2/3/4/6/7/8/9 and write commands CMD1/CMD5
  * ordinary 9-byte ACK parsing
  * SRAM load (CMD0 + CMD1 chunks + optional CMD2 jump)
  * authorized flash update (CMD3 + CMD4 + CMD5 + CMD6 + CMD9)
  * image inspection/packing for the 256-byte ROM header

The ROM is unauthenticated and does not validate destinations or payloads.
Use only on a trusted link and against a known flash/partition plan.
"""

from __future__ import annotations

import argparse
import struct
import sys
import time
from dataclasses import dataclass
from pathlib import Path

HEADER_SIZE = 256
MAX_PAYLOAD = 0x20000
ROM_WORKSPACE = 0x1FFFE000


class RomProtocolError(RuntimeError):
    """Framing, CRC, ACK or timeout failure."""


# --------------------------------------------------------------------------- CRC


def rom_crc(data: bytes, crc: int = 0xFFFF) -> int:
    """CRC-16/MODBUS: reflected poly 0xA001, init 0xFFFF, xorout 0."""
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0xA001 if crc & 1 else 0)
    return crc & 0xFFFF


# ------------------------------------------------------------------------ frames


def _frame(cmd: int, params: bytes, payload: bytes = b"") -> bytes:
    body = bytes((0xFE, cmd)) + params + payload
    return body + struct.pack(">H", rom_crc(body)) + b"\xFD"


def fixed_request(cmd: int, value: int = 0) -> bytes:
    """Build a 9-byte request for CMD0/2/3/4/6/7/8/9."""
    if cmd not in (0, 2, 3, 4, 6, 7, 8, 9):
        raise ValueError(f"CMD{cmd} is not a fixed-length command")
    if cmd in (2, 7, 9) and value != 0:
        raise ValueError(f"CMD{cmd} reserved parameters must be zero")
    if not 0 <= value <= 0xFFFFFFFF:
        raise ValueError("value must fit 32 bits")
    return _frame(cmd, struct.pack(">I", value))


def write_request(cmd: int, offset: int, payload: bytes) -> bytes:
    """Build CMD1 (16-bit offset) or CMD5 (24-bit offset) write requests."""
    payload = bytes(payload)
    n = len(payload)
    if not 1 <= n <= 256:
        raise ValueError("payload must be 1..256 bytes")
    if cmd == 1:
        if not 0 <= offset <= 0xFFFF:
            raise ValueError("CMD1 offset must fit 16 bits")
        params = struct.pack(">HH", n, offset)
    elif cmd == 5:
        if not 0 <= offset <= 0xFFFFFF:
            raise ValueError("CMD5 offset must fit 24 bits")
        if (offset & 0xFF) + n > 256:
            raise ValueError("CMD5 payload crosses a 256-byte page boundary")
        params = bytes((n & 0xFF,)) + offset.to_bytes(3, "big")
    else:
        raise ValueError("write command must be CMD1 or CMD5")
    return _frame(cmd, params, payload)


def parse_ack(frame: bytes, cmd: int, expected_params: bytes | None = None) -> bytes:
    """Validate an ordinary 9-byte ACK and return its four parameter bytes."""
    frame = bytes(frame)
    if len(frame) != 9:
        raise RomProtocolError(f"ACK length {len(frame)} != 9")
    if frame[0] != 0xFE or frame[-1] != 0xFD:
        raise RomProtocolError("ACK is not FE ... FD")
    if frame[1] != (cmd | 0x80):
        raise RomProtocolError(f"ACK command 0x{frame[1]:02x} != CMD{cmd}")
    if int.from_bytes(frame[6:8], "big") != rom_crc(frame[:6]):
        raise RomProtocolError("ACK CRC mismatch")
    params = frame[2:6]
    if expected_params is not None and params != bytes(expected_params):
        raise RomProtocolError(
            f"ACK params {params.hex()} != expected {bytes(expected_params).hex()}"
        )
    return params


# ------------------------------------------------------------------ image format


@dataclass
class Image:
    payload: bytes
    vector_base: int
    length: int

    @property
    def initial_sp(self) -> int:
        return struct.unpack_from("<I", self.payload, 0)[0]

    @property
    def reset_vector(self) -> int:
        return struct.unpack_from("<I", self.payload, 4)[0]


def inspect_image(path: str | Path) -> Image:
    """Parse a 256-byte-header .img and apply conservative safety checks."""
    data = Path(path).read_bytes()
    if len(data) < HEADER_SIZE + 8:
        raise ValueError("image is shorter than the header and vector pair")
    length, vector_base = struct.unpack_from(">II", data, 0)
    if not 8 <= length <= MAX_PAYLOAD:
        raise ValueError(f"invalid payload length {length}")
    if len(data) < HEADER_SIZE + length:
        raise ValueError("image is truncated relative to its header length")
    physical = vector_base
    if 0x20000000 <= physical < 0x20010000:
        physical -= 0x10000
    if physical & 3 or physical < 0x1FFE0000:
        raise ValueError("vector base is not aligned SRAM")
    if physical + length > ROM_WORKSPACE:
        raise ValueError("payload overlaps live ROM workspace")
    payload = data[HEADER_SIZE:HEADER_SIZE + length]
    msp, reset = struct.unpack_from("<II", payload, 0)
    if msp & 7:
        raise ValueError("initial SP is not 8-byte aligned")
    if not reset & 1:
        raise ValueError("reset vector lacks the Thumb bit")
    entry = reset & ~1
    if not vector_base <= entry < vector_base + length:
        raise ValueError("reset vector is outside the payload")
    return Image(payload=payload, vector_base=vector_base, length=length)


def pack_image(payload: bytes, vector_base: int = 0x1FFF0000) -> bytes:
    """Build the ROM .img: big-endian length/destination, then the payload."""
    if not 8 <= len(payload) <= MAX_PAYLOAD:
        raise ValueError("payload length out of range")
    if vector_base & 3:
        raise ValueError("vector base must be word-aligned")
    header = struct.pack(">II", len(payload), vector_base)
    return header + bytes(HEADER_SIZE - len(header)) + payload


# --------------------------------------------------------------------- transport


class BootRom:
    """Protocol driver over any byte transport (pyserial, socket, test double)."""

    def __init__(self, read, write, timeout: float = 2.0, trace: bool = False):
        self._read = read
        self._write = write
        self.timeout = timeout
        self.trace = trace

    # -- low level ---------------------------------------------------------
    def _recv(self, n: int) -> bytes:
        data = b""
        deadline = time.monotonic() + self.timeout
        while len(data) < n:
            chunk = self._read(n - len(data))
            if chunk:
                data += chunk
                continue
            if time.monotonic() > deadline:
                raise RomProtocolError(f"timeout waiting for {n} bytes")
        if self.trace:
            print(f"RX {data.hex()}", file=sys.stderr)
        return data

    def _send(self, data: bytes) -> None:
        if self.trace:
            print(f"TX {data.hex()}", file=sys.stderr)
        self._write(data)

    def _command(self, frame: bytes, cmd: int, params: bytes | None = None) -> bytes:
        self._send(frame)
        return parse_ack(self._recv(9), cmd, params)

    # -- handshake ---------------------------------------------------------
    def wait_handshake(self, timeout: float | None = None) -> None:
        """Wait for the ROM's 0x55 probe, answer 0xAA."""
        deadline = time.monotonic() + (timeout if timeout is not None else self.timeout)
        while True:
            byte = self._recv(1)
            if byte == b"\x55":
                self._send(b"\xAA")
                return
            if time.monotonic() > deadline:
                raise RomProtocolError("no 0x55 handshake probe")

    # -- fixed commands ----------------------------------------------------
    def cmd0(self, base: int) -> int:
        ack = self._command(fixed_request(0, base), 0)
        return int.from_bytes(ack, "big")

    def cmd2(self, wait_ack: bool = False) -> bytes:
        """Jump to MSP/PC at 0x1FFF0000.

        The ROM may ACK before jumping, but an application that reinitializes
        the UART can discard that ACK from the TX FIFO. Do not depend on it;
        optionally try to parse it.
        """
        self._send(fixed_request(2))
        if not wait_ack:
            return b""
        try:
            return parse_ack(self._recv(9), 2)
        except RomProtocolError:
            return b""

    def cmd3(self, flash_base: int) -> int:
        ack = self._command(fixed_request(3, flash_base), 3)
        return int.from_bytes(ack, "big")

    def cmd4(self, length: int) -> int:
        """Erase header+payload; the ROM ACKs before writing the header."""
        ack = self._command(fixed_request(4, length), 4)
        return int.from_bytes(ack, "big")

    def cmd6(self, length: int) -> int:
        ack = self._command(fixed_request(6, length), 6)
        return (ack[0] << 8) | ack[1]

    def cmd7(self) -> None:
        """Empty dispatch in this ROM: no flash run and no ACK."""
        self._send(fixed_request(7))

    def cmd9(self) -> int:
        ack = self._command(fixed_request(9), 9)
        return int.from_bytes(ack, "big")

    def cmd8(self, length: int) -> bytes:
        """Read the ROM stream. Its CRC omits the final block (ROM defect)."""
        self._send(fixed_request(8, length))
        header = self._recv(2)
        if header != b"\xFE\x88":
            raise RomProtocolError(f"CMD8 stream header {header.hex()}")
        payload = self._recv(length)
        self._recv(3)  # defective CRC + FD
        return payload

    # -- write commands ----------------------------------------------------
    def cmd1(self, offset: int, payload: bytes) -> bytes:
        n = len(payload)
        ack = self._command(write_request(1, offset, payload), 1)
        expected = struct.pack(">HH", n, offset)
        if ack != expected:
            raise RomProtocolError("CMD1 ACK echo mismatch")
        return ack

    def cmd5(self, offset: int, payload: bytes) -> bytes:
        n = len(payload)
        ack = self._command(write_request(5, offset, payload), 5)
        expected = bytes((n & 0xFF,)) + offset.to_bytes(3, "big")
        if ack != expected:
            raise RomProtocolError("CMD5 ACK echo mismatch")
        return ack

    # -- sequences ---------------------------------------------------------
    def load_sram(self, image: Image, base: int = 0x1FFF0000, jump: bool = False) -> None:
        """Write the payload to SRAM at `base`; CMD2 jumps to 0x1FFF0000."""
        self.cmd0(base)
        for offset in range(0, image.length, 256):
            self.cmd1(offset, image.payload[offset:offset + 256])
        if jump:
            self.cmd2()

    def wait_flash_length(self, length: int, retries: int = 100, delay: float = 0.01) -> None:
        """CMD4 ACKs before writing the header; poll CMD9 until it matches."""
        for _ in range(retries):
            if self.cmd9() == length:
                return
            time.sleep(delay)
        raise RomProtocolError("flash header length did not settle")

    def verify_erased(self, length: int) -> None:
        """Read the payload region and require 0xFF before programming.

        The ROM's CMD4 erase is not effective on every flash part; without this
        check, CMD5 page programs would silently AND new data with old bytes.
        """
        data = self.cmd8(length)
        for offset, byte in enumerate(data):
            if byte != 0xFF:
                raise RomProtocolError(
                    f"flash payload not erased at offset {offset} (0x{byte:02x}); "
                    "CMD4 erase ineffective - erase via JTAG or a pre-erased sector"
                )

    def flash_image(self, image: Image, flash_base: int, base: int | None = None,
                    verify_erase: bool = True) -> None:
        """Program a full .img at `flash_base` (authorized update only).

        The ROM's CMD4 uses a 4 KiB (0x20) erase. Compatibility is flash-part
        dependent: a P25Q16 supports it, an EPCS4 ignores it (pre-erase that block
        with 0xD8). The payload is verified as 0xFF before CMD5, and a non-erased
        region raises instead of ANDing old data.
        """
        self.cmd3(flash_base)
        self.cmd4(image.length)
        self.wait_flash_length(image.length)
        if verify_erase:
            self.verify_erased(image.length)
        for offset in range(0, image.length, 256):
            self.cmd5(offset, image.payload[offset:offset + 256])
        self.cmd6(image.length)
        if self.cmd9() != image.length:
            raise RomProtocolError("stored flash length mismatch")


# ------------------------------------------------------------------------- CLI


def _open_port(path: str, baud: int, timeout: float):
    try:
        import serial
    except ImportError as exc:
        raise SystemExit("pyserial is required for the CLI: pip install pyserial") from exc
    port = serial.Serial(path, baud, timeout=0.1)
    return port, lambda n: port.read(n), port.write


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)

    p = sub.add_parser("inspect", help="parse and check a .img offline")
    p.add_argument("image")

    p = sub.add_parser("handshake", help="wait for 0x55 and answer 0xAA")
    p.add_argument("--port", required=True)
    p.add_argument("--baud", type=int, default=115200)
    p.add_argument("--timeout", type=float, default=10.0)

    p = sub.add_parser("load-sram", help="CMD0 + CMD1 chunks, optional CMD2")
    p.add_argument("--port", required=True)
    p.add_argument("--baud", type=int, default=115200)
    p.add_argument("--image", required=True)
    p.add_argument("--base", type=lambda s: int(s, 0), default=0x1FFF0000)
    p.add_argument("--jump", action="store_true")

    p = sub.add_parser("flash", help="CMD3/4/5/6/9 authorized flash update")
    p.add_argument("--port", required=True)
    p.add_argument("--baud", type=int, default=115200)
    p.add_argument("--image", required=True)
    p.add_argument("--flash-base", type=lambda s: int(s, 0), required=True)
    p.add_argument("--base", type=lambda s: int(s, 0), default=None)

    args = parser.parse_args(argv)

    if args.action == "inspect":
        img = inspect_image(args.image)
        print(f"length={img.length} vector_base=0x{img.vector_base:08X} "
              f"sp=0x{img.initial_sp:08X} reset=0x{img.reset_vector:08X}")
        return 0

    port, read, write = _open_port(args.port, args.baud, 0.1)
    rom = BootRom(read, write, timeout=2.0, trace=False)
    try:
        rom.wait_handshake()
        if args.action == "handshake":
            print("handshake OK")
        elif args.action == "load-sram":
            img = inspect_image(args.image)
            rom.load_sram(img, base=args.base, jump=args.jump)
            print(f"SRAM load OK: {img.length} bytes at 0x{args.base:08X}")
        elif args.action == "flash":
            img = inspect_image(args.image)
            rom.flash_image(img, args.flash_base, args.base)
            print(f"flash update OK: {img.length} bytes at 0x{args.flash_base:08X}")
    finally:
        port.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
