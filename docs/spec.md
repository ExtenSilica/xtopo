# Xtopo specification

This note records the encoding that was built and measured. It is not a claim that the counts are new. Area, perimeter and the Euler number of a binary image are local properties in the sense of Gray (IEEE Trans. Computers, 1971). US7027649B1 computes an Euler number of a binary image by another organization of the same kind of quantity.

## Encoding

CUSTOM-0 (`opcode = 0b0001011`), `funct7 = 0`. Any other `funct7`, and `funct3` 010, does not complete.

| Mnemonic | funct3 | rs1 | rs2 | rd |
| --- | --- | --- | --- | --- |
| `tp.cfg` | 000 | width, clamped at 1024 | threshold, low 8 bits | x0 |
| `tp.px8` | 001 | pixels 0..3, pixel 0 in bits 7:0 | pixels 4..7, pixel 4 in bits 7:0 | x0 |
| `tp.eol` | 011 | x0 | x0 | x0 |
| `tp.get` | 100 | selector 0..3; bits 31:2 must be 0 | x0 | `n`, `e_h`, `e_v` or `f` |

A pixel is foreground when its value is greater than or equal to the threshold. The last group of a row is masked once, from `width mod 8`, at `tp.cfg`. A remainder of 0 masks every pixel of that group. Invalid pixels of the tail are forced to zero so they do not create an edge.

`tp.get` does not return chi or the perimeter. The software that was measured computes both:

```
chi       = n - e_h - e_v + f
perimeter = 4*n - 2*(e_h + e_v)
```

## Compared outputs

The platform harness declares `n_out = 24`. Each side writes six little-endian 32-bit words, in this order:

1. `n`
2. `e_h`
3. `e_v`
4. `f`
5. chi, as a 32-bit two's-complement value
6. perimeter

`xs_ref` obtains the four counts in software and calls the same store function. `xs_acc` reads the four counts with `tp.get` selectors 0, 1, 2 and 3 and calls that store function. The harness compares every output byte. A difference in chi or in the perimeter fails the run, the same way a difference in `n` does.

## Not measured

`tp.bits` (`funct3` 010) took 64 already-binary pixels in one instruction. It was built in earlier design rounds (+1,414 LUT4, +141 flip-flops; Fmax 37.25 MHz without it and 36.52 MHz with it) and was removed from this version. A program that issues it in the present RTL does not complete. No cycle count, time or area published for this version includes it.

The fractions of the core at 512×512 and 1024×1024 are linear extrapolations of the per-pixel rate of the 64×46 frame that fits in the measured memory. Those two frames were not placed in memory and were not executed.
