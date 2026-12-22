#!/usr/bin/env python3
# Copyright (c) 2026 Mattias Holm
# SPDX-License-Identifier: Apache-2.0
"""Generate the bounded superscript table from pinned Unicode 16.0.0 data."""
import argparse
import hashlib
from pathlib import Path

DIGEST = "ff58e5823bd095166564a006e47d111130813dcf8bf234ef79fa51a870edb48f"
ROOT = Path(__file__).resolve().parents[2]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("unicode_data", type=Path)
    parser.add_argument("--output", type=Path, default=ROOT / "Sources/AsciiDocBibliography/CSLUnicodeSuperscriptData.swift")
    args = parser.parse_args()
    data = args.unicode_data.read_bytes()
    if hashlib.sha256(data).hexdigest() != DIGEST:
        parser.error("Expected the pinned Unicode 16.0.0 UnicodeData.txt digest")
    rows = []
    for line in data.decode("utf-8").splitlines():
        fields = line.split(";")
        if fields[5].startswith("<super> "):
            scalar = int(fields[0], 16)
            value = "".join("\\u{" + token.lower().lstrip("0") + "}" for token in fields[5].split()[1:])
            rows.append(f'        0x{scalar:X}: "{value}",')
    assert len(rows) == 249
    args.output.write_text(
        "// Copyright © 2024 Unicode, Inc.\n"
        "// SPDX-License-Identifier: Unicode-3.0\n"
        "// Generated from Unicode 16.0.0 UnicodeData.txt <super> mappings.\n"
        "// See Resources/Unicode/README.md for provenance, license and regeneration.\n"
        "enum CSLUnicodeSuperscriptData {\n"
        "    static let scalars: [UInt32:String] = [\n"
        + "\n".join(rows) + "\n    ]\n}\n",
        encoding="utf-8",
    )

if __name__ == "__main__":
    main()
