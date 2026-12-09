#!/usr/bin/env python3
"""Package a linked SRAM payload for the AGM boot ROM; never program hardware."""

import argparse
from pathlib import Path
import struct

LOAD_BASE = 0x1FFF0000
STACK_TOP = 0x1FFFE000
STACK_MARGIN = 8192
ROM_WORKSPACE = 0x1FFFE000
HEADER_SIZE = 256


def pack_payload(payload: bytes) -> bytes:
    if len(payload) < 8:
        raise ValueError("payload lacks the initial SP and reset vector")
    payload_end = LOAD_BASE + len(payload)
    if payload_end > STACK_TOP - STACK_MARGIN:
        raise ValueError("payload exceeds the 56 KiB partition with 8 KiB stack reserve")
    if payload_end > ROM_WORKSPACE:
        raise ValueError("payload overlaps the live boot ROM workspace")
    initial_sp, reset = struct.unpack_from("<II", payload)
    if initial_sp != STACK_TOP or initial_sp & 7:
        raise ValueError("initial SP must be 8-byte aligned at 0x1FFFE000")
    if not reset & 1:
        raise ValueError("reset vector must contain the Thumb entry bit")
    entry = reset & ~1
    if not LOAD_BASE + 8 <= entry < payload_end:
        raise ValueError("reset entry must point inside the loaded payload after the vector pair")
    header = struct.pack(">II", len(payload), LOAD_BASE) + bytes(HEADER_SIZE - 8)
    return header + payload


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("payload", type=Path, help="objcopy raw SRAM .bin")
    parser.add_argument("image", type=Path, help="output ROM .img")
    args = parser.parse_args()
    if args.payload.resolve() == args.image.resolve():
        parser.error("payload and image paths must differ")
    try:
        image = pack_payload(args.payload.read_bytes())
    except (OSError, ValueError) as exc:
        parser.error(str(exc))
    args.image.write_bytes(image)
    print(f"{args.image}: {len(image) - HEADER_SIZE} payload bytes at 0x{LOAD_BASE:08X}")


if __name__ == "__main__":
    main()
