#!/usr/bin/env python3
"""Check Linux development ECI symbols and reject leakage of internal API."""

from __future__ import annotations

import argparse
import ctypes
from pathlib import Path

from verify_pe_exports import declared_exports


def check_universal_rate(library: ctypes.CDLL) -> None:
    """Every host, including the NVDA add-on, looks its rate up here."""
    convert = library.eciSpeedFromRate
    convert.argtypes, convert.restype = (ctypes.c_int, ctypes.c_int), ctypes.c_int
    for rate in range(101):
        assert convert(rate, 0) == round(rate / 100 * 110 + 40), rate
        assert convert(rate, 1) == min(250, (8 * (40 + (116 * rate + 50) // 100) + 2) // 5), rate
    assert [convert(rate, 0) for rate in (0, 50, 100)] == [40, 95, 150]
    assert [convert(rate, 1) for rate in (0, 50, 100)] == [64, 157, 250]
    assert convert(-1, 0) == convert(101, 0) == convert(50, 2) == -1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path)
    parser.add_argument("--header", type=Path, required=True)
    args = parser.parse_args()
    public = declared_exports(args.header.read_text(encoding="utf-8"))
    library = ctypes.CDLL(str(args.library.resolve()))
    for name in sorted(public):
        getattr(library, name)
    for private in ("reloq_eci_reset_audio", "reloq_eci_render_controls", "reloq_eci_last_error",
                    "reloq_host_render_controls", "reloq_host_create"):
        try:
            getattr(library, private)
        except AttributeError:
            continue
        raise AssertionError(f"private or host symbol unexpectedly exported: {private}")
    check_universal_rate(library)
    print(f"Linux development ABI: {len(public)} ECI symbols, private API hidden")


if __name__ == "__main__":
    main()
