# Changelog

## 0.2.0

The measured frame and the test vectors use a synthetic image, generated in `examples/neorv32/gen_input.py`.
`tests/model.py` now runs from the package alone. The RTL, the header and the encoding are the same as in 0.1.0.

## 0.1.0

First measured package. Four instructions: `tp.cfg`, `tp.px8`, `tp.eol`, `tp.get`.
Chi and the perimeter are software. `tp.bits` (funct3 010) is reserved and was not measured.
