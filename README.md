# Xtopo

Four RISC-V instructions that accumulate the foreground pixel count `n`, the horizontal neighbor count `e_h`, the vertical neighbor count `e_v`, and the 2×2 square count `f` of one binary image. The predicate is pixel ≥ threshold. Chi and the perimeter are computed in software from those four counts:

- chi = n − e_h − e_v + f
- perimeter = 4n − 2(e_h + e_v)

This repository is an engineering record of that unit on NEORV32. It does not claim a new image algorithm. The local counts follow S. B. Gray, "Local Properties of Binary Images in Two Dimensions", IEEE Transactions on Computers, vol. C-20, no. 5, pp. 551–561, May 1971. A later hardware treatment of the Euler number is US7027649B1, "Computing the Euler number of a binary image".

**ISA:** RV32I or later · **Standard status:** custom · **Opcode:** CUSTOM-0, `funct7 = 0` · **License:** Apache-2.0

| Mnemonic | funct3 | Operation |
| --- | --- | --- |
| `tp.cfg` | 000 | width in `rs1` (clamped at 1024), threshold in `rs2`; clears the four counters |
| `tp.px8` | 001 | eight pixels; pixel 0 is `rs1[7:0]`, pixel 4 is `rs2[7:0]` |
| `tp.eol` | 011 | closes the row |
| `tp.get` | 100 | returns `n`, `e_h`, `e_v` or `f` for `rs1` 0..3 |

`funct3` 010 once held `tp.bits` (64 binary pixels in one instruction). That unit was built in earlier design rounds (+1,414 LUT4, +141 flip-flops; Fmax 37.25 MHz without it and 36.52 MHz with it) and was removed from this version to simplify. The encoding does not complete in the present RTL.

**DOI (all versions):** [10.5281/zenodo.25222221](https://doi.org/10.5281/zenodo.25222221) · **Paper:** [10.5281/zenodo.25400624](https://doi.org/10.5281/zenodo.25400624)

Version 0.2.0 replaces the test image with a synthetic one; the preprint describes 0.1.0.

Full definition: [`docs/spec.md`](docs/spec.md). The engineering record is [`paper/xtopo-report.pdf`](paper/xtopo-report.pdf); that preprint replaces the two-page record that shipped with release v0.1.0.

## What is in the package

| Path | Content |
| --- | --- |
| `docs/spec.md` | Encoding, the six compared outputs, and what was not measured |
| `sw/xtopo.h` | C intrinsics for the four instructions |
| `rtl/neorv32/neorv32_cpu_alu_cfu.vhd` | Drop-in NEORV32 Custom Functions Unit |
| `rtl/tb/` | GHDL trace and the back-to-back stall test |
| `examples/server/` | The program measured by the platform harness |
| `examples/neorv32/` | The program that shipped with package 0.2.0 |
| `tests/model.py` | Host model. Chi and the perimeter are checked here, not in the unit |

## Measured program

`examples/server/xs_user.c` has two functions. (`examples/neorv32/xs_user.c` is the slower program of package 0.2.0.) Both write the same six little-endian words: `n`, `e_h`, `e_v`, `f`, chi, perimeter.

- `xs_ref` is the software: SWAR compare, masks of 32 pixels and carry-save counts. It computes chi and the perimeter in `store6`.
- `xs_acc` issues `tp.cfg`, `tp.px8`, `tp.eol` and `tp.get` of selectors 0..3, then the same `store6`.

The harness compares all 24 output bytes. The two sides match only when all six values match.

## Results

**3.7× faster** in time than the fastest software we know, which has no tables (ExtenSilica server, NEORV32 v1.13.8.2, ECP5 LFE5U-45F, five place-and-route seeds). One 64×46 frame takes 28,020 cycles with `xs_ref` and 6,574 cycles with `xs_acc`, both with an empty call of 34 cycles: 343.851 µs against 92.832 µs. Earlier versions of this page showed 4.1×. That comparison used software that was not the fastest one we know; the erratum is on the [extension page](https://extensilica.com/package/xtopo).

Inside the same SoC, Xtopo adds **654 LUT4, 535 flip-flops and 2 block RAMs**. Median Fmax goes from 81.39 to 70.45 MHz (66.62–72.11), a loss of 13%.

## Use it on the NEORV32

1. Copy `rtl/neorv32/neorv32_cpu_alu_cfu.vhd` over `rtl/core/neorv32_cpu_alu_cfu.vhd`.
2. Set `RISCV_ISA_Xcfu => true`.
3. Include `sw/xtopo.h`. Call `tp_cfg`, `tp_px8`, `tp_eol` and `tp_get`. Compute chi and the perimeter from the four returned counts.
