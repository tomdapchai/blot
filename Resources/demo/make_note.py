#!/usr/bin/env python3
"""Writes a .note package with text and three images, for UI checks.

Usage: make_note.py <parent-dir> [stem]

The package is <parent-dir>/<stem>.note. The stem is also the tab and window
title, so `uicheck.sh` passes a unique one per run.
"""
import hashlib
import json
import os
import struct
import sys
import zlib


def png(width, height, rgb):
    def chunk(tag, payload):
        body = tag + payload
        return struct.pack(">I", len(payload)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    rows = b""
    for y in range(height):
        rows += b"\x00"
        shade = 0.75 + 0.25 * (y / max(1, height - 1))
        for _ in range(width):
            rows += bytes(int(c * shade) for c in rgb)
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", header)
            + chunk(b"IDAT", zlib.compress(rows, 6))
            + chunk(b"IEND", b""))


def main():
    parent = sys.argv[1]
    stem = sys.argv[2] if len(sys.argv) > 2 else "UI Check"
    root = os.path.join(parent, stem + ".note")
    assets = os.path.join(root, "assets")
    os.makedirs(assets, exist_ok=True)

    images = (
        png(1600, 900, (54, 102, 226)),
        png(640, 360, (38, 166, 154)),
        png(320, 480, (239, 143, 61)),
    )
    hashes = []
    for data in images:
        digest = hashlib.sha256(data).hexdigest()
        with open(os.path.join(assets, digest + ".png"), "wb") as handle:
            handle.write(data)
        hashes.append(digest)

    # Three width cases, each on its own line under a caption: one wider than
    # the text column (so the cell has to clamp it), one at its natural width,
    # and one the user narrowed. Text after an image starts with "\n" because
    # that is the shape an insert leaves on disk.
    note = {
        "version": 1,
        "blocks": [
            {"type": "text", "text": "UI check note\n\tindented line\noversized\n"},
            {"type": "image", "hash": hashes[0], "width": None},
            {"type": "text", "text": "\nnatural\n"},
            {"type": "image", "hash": hashes[1], "width": None},
            {"type": "text", "text": "\nnarrowed\n"},
            {"type": "image", "hash": hashes[2], "width": 240},
            {"type": "text", "text": "\nafter the last image\n"},
        ],
    }
    with open(os.path.join(root, "content"), "w") as handle:
        json.dump(note, handle, indent=2)


if __name__ == "__main__":
    main()
