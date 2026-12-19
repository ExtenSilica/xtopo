#!/usr/bin/env python3
"""Mailbox image for the platform harness.

The pixels are the first 46 rows of the 64x64 synthetic image below.
Threshold 156. The script prints n, e_h, e_v, f, chi and the perimeter.
"""
import struct
import sys
from pathlib import Path

W, H, T = 64, 46, 156


def frame(w=64, h=64):
    """Synthetic grayscale image. Nothing in it comes from a photograph or artwork.

    Dark noise, and bright noise inside a ring, a disc, a checkered patch, a
    diagonal and a bar that touches both edges. The noise is a fixed LCG.
    """
    s, out = 1, bytearray()
    for y in range(h):
        for x in range(w):
            s = (s * 1103515245 + 12345) & 0xFFFFFFFF
            ring = 81 <= (x - 18) ** 2 + (y - 16) ** 2 <= 196
            disc = (x - 46) ** 2 + (y - 14) ** 2 <= 100
            check = 8 <= x < 24 and 34 <= y < 42 and (x + y) % 2 == 0
            diagonal = 30 <= x < 46 and y == x
            bar = 43 <= y < 47
            bright = ring or disc or check or diagonal or bar
            out.append((160 if bright else 20) + ((s >> 16) % 90))
    return bytes(out)


PIXELS = frame()[: W * H]


def counts(px, w, h, t):
    bits = [1 if p >= t else 0 for p in px]
    n = eh = ev = f = 0
    for y in range(h):
        for x in range(w):
            here = bits[y * w + x]
            n += here
            if x + 1 < w:
                eh += here & bits[y * w + x + 1]
            if y + 1 < h:
                ev += here & bits[(y + 1) * w + x]
            if x + 1 < w and y + 1 < h:
                f += here & bits[y * w + x + 1] & bits[(y + 1) * w + x] & bits[(y + 1) * w + x + 1]
    chi = n - eh - ev + f
    per = 4 * n - 2 * (eh + ev)
    return n, eh, ev, f, chi, per


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: gen_input.py xs_input.bin")
    if len(PIXELS) != W * H:
        raise SystemExit(f"pixels are {len(PIXELS)} bytes")
    body = struct.pack("<HHHH", W, H, T, 0) + PIXELS
    blob = struct.pack("<II", 0x5853494E, len(body)) + body
    Path(sys.argv[1]).write_bytes(blob)
    print(f"xs_input {len(blob)} bytes n_in {len(body)} counts {counts(PIXELS, W, H, T)}")


if __name__ == "__main__":
    main()
