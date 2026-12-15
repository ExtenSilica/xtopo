#!/usr/bin/env python3
"""Host oracle for Xtopo. Foreground bit is set iff pixel >= threshold.

The multiply join packs pixel 0 of a group into bit 3 of the nibble.
Words are built by shifting that nibble upward, so pixel 0 of a
32-pixel word lands in bit 31. Horizontal pairs are popcount(A & (A>>1)),
and the edge bit carried into the next word is bit 0 of this word.
"""
import json
import sys
from pathlib import Path

W0 = 64
HERE = Path(__file__).resolve().parent


def swar_mask(x, t):
    x &= 0xFFFFFFFF
    if t >= 128:
        bias = ((0x80 - (t - 128)) * 0x01010101) & 0xFFFFFFFF
        return ((x & 0x7F7F7F7F) + bias) & x & 0x80808080
    bias = ((0x80 - t) * 0x01010101) & 0xFFFFFFFF
    return (((x & 0x7F7F7F7F) + bias) & 0x80808080) | (x & 0x80808080)


def join_mul(r):
    return (((r & 0xFFFFFFFF) >> 7) * 0x08040201) >> 24


def join_shift(r):
    r &= 0xFFFFFFFF
    return ((r >> 4) & 8) | ((r >> 13) & 4) | ((r >> 22) & 2) | ((r >> 31) & 1)


def pack4(px, t, join):
    return join(swar_mask(px, t)) & 0xF


def binarize_words(pixels, width, t, join=join_mul):
    """32-pixel words, pixel 0 in bit 31. Last word is padded with zeros."""
    words = []
    row_words = (width + 31) // 32
    for y in range(len(pixels) // width):
        row = pixels[y * width:(y + 1) * width]
        accs = []
        for w in range(row_words):
            acc = 0
            for i in range(8):
                base = w * 32 + 4 * i
                if base >= width:
                    nib = 0
                else:
                    chunk = [row[base + k] if base + k < width else 0 for k in range(4)]
                    # A byte past the row is not a pixel. Force it below any
                    # threshold by using 0 and then clearing if base+k >= width.
                    px = 0
                    alive = 0
                    for k in range(4):
                        if base + k < width:
                            px |= chunk[k] << (8 * k)
                            alive |= 0xFF << (8 * k)
                    nib = pack4(px, t, join)
                    # Drop nibbles bits whose pixel is past the row.
                    keep = 0
                    for k in range(4):
                        if base + k < width and (nib & (8 >> k)):
                            keep |= 8 >> k
                    nib = keep
                acc = ((acc << 4) | nib) & 0xFFFFFFFF
            accs.append(acc)
        words.append(accs)
    return words


def popcount(x):
    return (x & 0xFFFFFFFF).bit_count()


def topo_words(words):
    n = eh = ev = f = 0
    prev = [0] * len(words[0])
    for row in words:
        ha = 0
        hc = 0
        nxt = []
        for w, a in enumerate(row):
            b = prev[w]
            c = a & b
            n += popcount(a)
            eh += popcount(a & (((a >> 1) | (ha << 31)) & 0xFFFFFFFF))
            ev += popcount(c)
            f += popcount(c & (((c >> 1) | (hc << 31)) & 0xFFFFFFFF))
            ha = a & 1
            hc = c & 1
            nxt.append(a)
        prev = nxt
    return n, eh, ev, f


def topo_pixels(pixels, width, t):
    height = len(pixels) // width
    bits = [1 if p >= t else 0 for p in pixels]
    n = eh = ev = f = 0
    for y in range(height):
        for x in range(width):
            here = bits[y * width + x]
            n += here
            if x + 1 < width:
                eh += here & bits[y * width + x + 1]
            if y + 1 < height:
                ev += here & bits[(y + 1) * width + x]
            if x + 1 < width and y + 1 < height:
                f += here & bits[y * width + x + 1] & bits[(y + 1) * width + x] & bits[(y + 1) * width + x + 1]
    return n, eh, ev, f


def check_formula():
    for t in range(256):
        for v in range(256):
            bit = (swar_mask(v, t) >> 7) & 1
            if bit != int(v >= t):
                raise SystemExit(f"formula {t} {v}")
    for bits in range(16):
        r = 0
        for i in range(4):
            if (bits >> i) & 1:
                r |= 0x80 << (8 * i)
        if (join_mul(r) & 0xF) != (join_shift(r) & 0xF):
            raise SystemExit(f"joins differ {bits:04b}")


def check_topology():
    def ones(w, h, t=0):
        return topo_pixels([255] * (w * h), w, t), binarize_and(w, h, 255, t)

    def binarize_and(w, h, val, t):
        return topo_words(binarize_words([val] * (w * h), w, t))

    # 2x2 block
    pix = [0, 0, 0, 0,
           0, 255, 255, 0,
           0, 255, 255, 0,
           0, 0, 0, 0]
    if topo_pixels(pix, 4, 128) != (4, 2, 2, 1):
        raise SystemExit(f"2x2 {topo_pixels(pix, 4, 128)}")
    if topo_words(binarize_words(pix, 4, 128)) != (4, 2, 2, 1):
        raise SystemExit("2x2 words")
    # isolated corners and a checkerboard row
    for w, h in ((1, 1), (7, 3), (8, 2), (9, 4), (15, 5), (17, 3),
                 (63, 2), (64, 3), (65, 2), (100, 3), (1024, 2)):
        for t in (0, 1, 127, 128, 156, 255):
            img = []
            for y in range(h):
                for x in range(w):
                    if (x, y) in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)):
                        img.append(255)
                    elif x == 0 or y == 0 or x == w - 1 or y == h - 1:
                        img.append(200 if (x + y) & 1 else 10)
                    else:
                        img.append((x * 17 + y * 31 + t) & 255)
            a = topo_pixels(img, w, t)
            b = topo_words(binarize_words(img, w, t, join_mul))
            c = topo_words(binarize_words(img, w, t, join_shift))
            if a != b or a != c:
                raise SystemExit(f"mismatch {w}x{h} t={t} pix {a} mul {b} shift {c}")
    # all 0, all 1, checkerboard
    for w, h, t, fill in (
        (13, 4, 128, lambda x, y: 0),
        (13, 4, 128, lambda x, y: 255),
        (13, 4, 128, lambda x, y: 255 if (x + y) & 1 else 0),
        (8, 8, 0, lambda x, y: 0),
        (9, 1, 255, lambda x, y: 255),
    ):
        img = [fill(x, y) for y in range(h) for x in range(w)]
        a = topo_pixels(img, w, t)
        b = topo_words(binarize_words(img, w, t))
        if a != b:
            raise SystemExit(f"fill mismatch {a} {b}")


class Engine:
    """Instruction-level model. Bit 0 of a chunk is the first pixel."""

    def __init__(self):
        self.reset()

    def reset(self):
        self.width = 0
        self.thr = 0
        self.col = 0
        self.n = self.eh = self.ev = self.f = 0
        self.cur = [0] * 1024
        self.prev = [0] * 1024

    def cfg(self, width, thr):
        self.reset()
        self.width = min(int(width), 1024)
        self.thr = int(thr) & 255

    def _apply(self, bits, nbits):
        for i in range(nbits):
            if self.col + i >= self.width:
                break
            b = bits[i] & 1
            p = self.prev[self.col + i]
            c = b & p
            self.n += b
            self.ev += b & p
            if i == 0:
                if self.col:
                    left = self.cur[self.col - 1]
                    left_c = left & self.prev[self.col - 1]
                    self.eh += b & left
                    self.f += c & left_c
            else:
                self.eh += b & bits[i - 1]
                prev_c = (bits[i - 1] & 1) & self.prev[self.col + i - 1]
                self.f += c & prev_c
            self.cur[self.col + i] = b
        self.col += nbits

    def px8(self, rs1, rs2):
        bits = [((rs1 >> (8 * k)) & 255) >= self.thr for k in range(4)]
        bits += [((rs2 >> (8 * k)) & 255) >= self.thr for k in range(4)]
        self._apply(bits, 8)

    def bits(self, rs1, rs2):
        bits = [(rs1 >> i) & 1 for i in range(32)] + [(rs2 >> i) & 1 for i in range(32)]
        self._apply(bits, 64)

    def eol(self):
        self.prev = self.cur
        self.cur = [0] * 1024
        self.col = 0

    def get(self, sel):
        if sel == 0:
            return self.n
        if sel == 1:
            return self.eh
        if sel == 2:
            return self.ev
        if sel == 3:
            return self.f
        if sel == 4:
            return (self.n - self.eh - self.ev + self.f) & 0xFFFFFFFF
        if sel == 5:
            return (4 * self.n - 2 * (self.eh + self.ev)) & 0xFFFFFFFF
        raise SystemExit(f"bad sel {sel}")

    def counts(self):
        chi = self.n - self.eh - self.ev + self.f
        per = 4 * self.n - 2 * (self.eh + self.ev)
        return self.n, self.eh, self.ev, self.f, chi, per


def run_image(pixels, width, height, thr, how):
    eng = Engine()
    eng.cfg(width, thr)
    for y in range(height):
        row = pixels[y * width:(y + 1) * width]
        if how == "px8":
            x = 0
            while x < width:
                rs1 = rs2 = 0
                for k in range(4):
                    if x + k < width:
                        rs1 |= row[x + k] << (8 * k)
                    if x + 4 + k < width:
                        rs2 |= row[x + 4 + k] << (8 * k)
                eng.px8(rs1, rs2)
                x += 8
        else:
            x = 0
            while x < width:
                if x % 64 == 0 and width - x >= 64:
                    rs1 = rs2 = 0
                    for i in range(32):
                        rs1 |= row[x + i] << i if False else 0
                    # already binary? no: tp.bits takes binary pixels.
                    # The caller binarizes. For the gray path we only use px8.
                    raise SystemExit("bits path is binary")
                else:
                    # tail via px8, including a short row
                    rs1 = rs2 = 0
                    for k in range(4):
                        if x + k < width:
                            rs1 |= row[x + k] << (8 * k)
                        if x + 4 + k < width:
                            rs2 |= row[x + 4 + k] << (8 * k)
                    eng.px8(rs1, rs2)
                    x += 8
        eng.eol()
    return eng.counts()


def run_binary(bits, width, height, how):
    eng = Engine()
    eng.cfg(width, 1)  # threshold unused by tp.bits
    for y in range(height):
        row = bits[y * width:(y + 1) * width]
        x = 0
        while x < width:
            use_bits = how == "bits" or (how == "mix" and x % 64 == 0 and width - x >= 64)
            if use_bits and x % 64 == 0:
                rs1 = rs2 = 0
                for i in range(32):
                    if x + i < width and row[x + i]:
                        rs1 |= 1 << i
                    if x + 32 + i < width and row[x + 32 + i]:
                        rs2 |= 1 << i
                eng.bits(rs1, rs2)
                x += 64
            else:
                rs1 = rs2 = 0
                for k in range(8):
                    if x + k < width and row[x + k]:
                        if k < 4:
                            rs1 |= 255 << (8 * k)  # pixel 255 >= thr 1
                        else:
                            rs2 |= 255 << (8 * (k - 4))
                eng.px8(rs1, rs2)
                x += 8
        eng.eol()
    return eng.counts()


def check_engine():
    images = []
    for w, h in ((1, 1), (7, 5), (8, 3), (9, 4), (15, 2), (63, 2),
                 (64, 3), (65, 2), (100, 2), (1024, 2)):
        for t in (0, 127, 128, 156, 255):
            img = [((x * 3 + y * 5) * 13 + t) & 255 for y in range(h) for x in range(w)]
            images.append((img, w, h, t))
    # constants
    images.append(([0] * 20, 10, 2, 0))
    images.append(([0] * 20, 10, 2, 1))
    images.append(([255] * 20, 10, 2, 255))
    images.append(([255 if (x + y) & 1 else 0 for y in range(6) for x in range(11)], 11, 6, 128))
    # single pixels
    for w, h, x0, y0 in ((9, 4, 0, 0), (9, 4, 8, 0), (9, 4, 0, 3), (9, 4, 8, 3), (64, 3, 63, 1)):
        img = [0] * (w * h)
        img[y0 * w + x0] = 255
        images.append((img, w, h, 128))
    for img, w, h, t in images:
        oracle = topo_pixels(img, w, t)
        got = run_image(img, w, h, t, "px8")
        if got[:4] != oracle:
            raise SystemExit(f"px8 {w}x{h} t={t} oracle {oracle} eng {got}")
        chi = oracle[0] - oracle[1] - oracle[2] + oracle[3]
        per = 4 * oracle[0] - 2 * (oracle[1] + oracle[2])
        if got[4] != chi or got[5] != per:
            raise SystemExit(f"chi/per {w}x{h} t={t} formula {(chi, per)} eng {got}")


def real_image():
    gray = (HERE / "crop.pgm").read_bytes()[len(b"P5\n64 64\n255\n"):]
    assert len(gray) == 4096
    t = json.loads((HERE / "expected.json").read_text())["threshold"]
    oracle = topo_pixels(list(gray), 64, t)
    words = topo_words(binarize_words(list(gray), 64, t))
    eng = run_image(list(gray), 64, 64, t, "px8")
    if oracle != words or eng[:4] != oracle:
        raise SystemExit(f"real image oracle {oracle} words {words} eng {eng}")
    return {"threshold": t, "n": oracle[0], "eh": oracle[1], "ev": oracle[2],
            "f": oracle[3], "chi": oracle[0] - oracle[1] - oracle[2] + oracle[3],
            "per": 4 * oracle[0] - 2 * (oracle[1] + oracle[2])}


def trace_px8(img, w, h, t):
    eng = Engine()
    ops = [("C", w & 0xFFFFFFFF, t & 0xFFFFFFFF)]
    eng.cfg(w, t)
    for y in range(h):
        row = img[y * w:(y + 1) * w]
        x = 0
        while x < w:
            rs1 = rs2 = 0
            for k in range(4):
                if x + k < w:
                    rs1 |= row[x + k] << (8 * k)
                if x + 4 + k < w:
                    rs2 |= row[x + 4 + k] << (8 * k)
            ops.append(("P", rs1, rs2))
            eng.px8(rs1, rs2)
            x += 8
        ops.append(("E",))
        eng.eol()
    for sel in range(4):
        ops.append(("G", sel, eng.get(sel)))
    return ops, eng.counts()


def trace_bits(img, w, h, t, mix):
    """Host-only model of a future tp.bits. This version does not emit it."""
    bits = [1 if p >= t else 0 for p in img]
    eng = Engine()
    ops = [("C", w & 0xFFFFFFFF, t & 0xFFFFFFFF)]
    eng.cfg(w, t)
    for y in range(h):
        row = bits[y * w:(y + 1) * w]
        x = 0
        while x < w:
            use_bits = (not mix) or (x % 64 == 0 and w - x >= 64)
            if use_bits and x % 64 == 0:
                rs1 = rs2 = 0
                for i in range(32):
                    if x + i < w and row[x + i]:
                        rs1 |= 1 << i
                    if x + 32 + i < w and row[x + 32 + i]:
                        rs2 |= 1 << i
                ops.append(("B", rs1, rs2))
                eng.bits(rs1, rs2)
                x += 64
            else:
                rs1 = rs2 = 0
                gray = img[y * w:(y + 1) * w]
                for k in range(4):
                    if x + k < w:
                        rs1 |= gray[x + k] << (8 * k)
                    if x + 4 + k < w:
                        rs2 |= gray[x + 4 + k] << (8 * k)
                ops.append(("P", rs1, rs2))
                eng.px8(rs1, rs2)
                x += 8
        ops.append(("E",))
        eng.eol()
    for sel in range(6):
        ops.append(("G", sel, eng.get(sel)))
    return ops, eng.counts()


def emit(ops, out):
    for op in ops:
        if op[0] == "E":
            out.append("E")
        elif op[0] == "C":
            out.append(f"C {op[1]:08x} {op[2]:08x}")
        elif op[0] in ("P", "B"):
            out.append(f"{op[0]} {op[1]:08x} {op[2]:08x}")
        else:
            out.append(f"G {op[1]:08x} {op[2]:08x}")


def write_vectors(path):
    check_formula()
    check_topology()
    check_engine()
    images = []
    for w, h in ((1, 1), (7, 5), (8, 3), (9, 4), (15, 2), (63, 2),
                 (64, 3), (65, 2), (100, 2), (1024, 2)):
        for t in (0, 127, 128, 156, 255):
            img = [((x * 3 + y * 5) * 13 + t) & 255 for y in range(h) for x in range(w)]
            images.append((img, w, h, t))
    images.append(([0] * 20, 10, 2, 0))
    images.append(([0] * 20, 10, 2, 1))
    images.append(([255] * 20, 10, 2, 255))
    images.append(([255 if (x + y) & 1 else 0 for y in range(6) for x in range(11)], 11, 6, 128))
    for w, h, x0, y0 in ((9, 4, 0, 0), (9, 4, 8, 0), (9, 4, 0, 3), (9, 4, 8, 3), (64, 3, 63, 1), (1, 1, 0, 0)):
        img = [0] * (w * h)
        img[y0 * w + x0] = 255
        images.append((img, w, h, 128))
    # real crop, plus a row whose width is not a multiple of 8 or 64
    gray = list((HERE / "crop.pgm").read_bytes()[len(b"P5\n64 64\n255\n"):])
    images.append((gray, 64, 64, 156))
    images.append((gray[:64 * 3], 64, 3, 1))
    images.append((gray[:13 * 5], 13, 5, 200))
    lines = []
    for img, w, h, t in images:
        oracle = topo_pixels(img, w, t)
        ops, got = trace_px8(img, w, h, t)
        if got[:4] != oracle:
            raise SystemExit(f"trace px8 {w}x{h} t={t} {got} {oracle}")
        chi = oracle[0] - oracle[1] - oracle[2] + oracle[3]
        per = 4 * oracle[0] - 2 * (oracle[1] + oracle[2])
        if got[4] != chi or got[5] != per:
            raise SystemExit(f"trace chi/per {w}x{h} t={t}")
        lines.append(f"# px8 {w}x{h} t={t}")
        emit(ops, lines)
    path.write_text("\n".join(lines) + "\n")
    print(f"wrote {path} lines {len(lines)}")


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "vec":
        write_vectors(Path(sys.argv[2]))
        return
    check_formula()
    check_topology()
    check_engine()
    meta = real_image()
    print("model ok", json.dumps(meta))


if __name__ == "__main__":
    main()
