# Measured programs

The C the ExtenSilica server measures. `xs_ref` is the software and `xs_acc` uses the
extension. Both write the same bytes, and the server compares them.

| File | Software side |
| --- | --- |
| `xs_user.c` | SWAR compare, 32-pixel masks, carry-save counts, no tables |

`manifest` describes the core of each side and `gen_input.py` writes the input. `xs.h`
comes from the server; on any other system, declare the two functions yourself.
