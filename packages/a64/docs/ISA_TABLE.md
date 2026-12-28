# The a64 instruction table

`isa/a64.isa` lists every AArch64 (A64) encoding the toolkit knows, one row
each — the same idea as the RISC-V emulator's `rv64gc.isa`, adapted to A64's
fixed-length 32-bit instructions. `tools/gen.nu` reads the table and writes
`src/gen/`:

| File | Holds |
| --- | --- |
| `ops.nu` | operation numbers `OP_…`, and per operation its fixed-bit `mask`/`match`, register fields, immediate format, operand string, class and name |
| `imm.nu` | reading each immediate format out of an instruction word and putting it back into one |
| `decode.nu` | `a64_decode`: bucket on the top byte, then mask/match inside the bucket |
| `disasm_tables.nu` | names and operand strings for the disassembler, whose code is `src/disasm.nu` |
| `encode.nu` | `a64_encode`: operation number + registers + immediate → instruction word |

After a change:

```
nurl tools/gen.nu        # build the generator
./tools/gen .            # write src/gen/
./tools/gen . --check    # verify that src/gen/ is what isa/ says
```

## Rows

```
# name | pattern | imm | operands | class
```

- **pattern** — the encoding, 32 characters, most significant bit first.
  `0` and `1` are fixed bits. Field letters:

  | letter | field | usual bits |
  | --- | --- | --- |
  | `d` | Rd / Rt (destination, target) | 4:0 |
  | `n` | Rn (first source, base) | 9:5 |
  | `m` | Rm (second source) | 20:16 |
  | `a` | Ra / Rt2 (accumulator, second of a pair) | 14:10 |
  | `c` | condition code (4 bits) | 15:12 or 3:0 |
  | `i` | immediate | varies |
  | `.` | a bit the hardware ignores | |
  | `_` | grouping only, no bit | |

  Sub-fields that are not registers, condition or the main immediate (shift
  types, scale bits, index modes) are written as **fixed bits, one row per
  variant** — e.g. `add` and `add …, lsl #12` are two rows. This keeps the
  generator simple and the table explicit: one row per encoding.

- **imm** — the immediate format, declared by an `imm` line (below), or `-`.

- **operands** — how the disassembler writes the instruction, e.g.
  `rd,rn,imm` or `rd,rn,rm,lsl#imm`. Register letters refer to the pattern
  fields; `imm` is the immediate; a condition letter prints the condition
  name (`eq ne cs cc mi pl vs vc hi ls ge lt gt le al`).

- **class** — what the instruction is to an engine (the emulator reads this;
  the toolkit itself only carries it as data). Classes are listed below.

## Immediate formats

```
imm NAME s|u BITS
```

`BITS` says which bit of the immediate each `i` of a pattern carries, from
the pattern's most significant `i` down; `a:b` is a run, commas separate
runs (an immediate split across the word, like `adr`'s immlo/immhi).
A row that names no format (`-`) but has `i` bits gets one from the
generator, `BITS_` and the places of those bits: they lie side by side in it,
so that decoding and encoding lose nothing.
Bits not named are zero. `s` sign-extends from the highest named bit, `u`
zero-extends. The immediate is a signed 64-bit value.

Examples (all verified against llvm-objdump encodings):

```
imm IMM12   u 11:0        # add/sub immediate, sh=0 row
imm IMM12S  u 23:12       # add/sub immediate, sh=1 row (value << 12)
imm IMM16   u 15:0         # movz/movn/movk, hw=0
imm IMM16S16 u 31:16       # … hw=1 (lsl #16)
imm IMM16S32 u 47:32       # … hw=2 (lsl #32)
imm IMM16S48 u 63:48       # … hw=3 (lsl #48)
imm SH6     u 5:0          # shifted-register shift amount (imm6)
imm Bcc     s 20:2         # b.cond: imm19 << 2, sign-extended
imm B26     s 27:2         # b/bl: imm26 << 2, sign-extended
imm CB19    s 20:2         # cbz/cbnz: imm19 << 2
imm ADR     s 1:0,20:2     # adr: immlo is the topmost run of the word, immhi the lower
imm ADRP    s 13:12,32:14  # adrp: the same, << 12
imm UOFF0   u 11:0         # ldr/str unsigned offset, scale 1 (b/h variants use their own)
imm UOFF2   u 13:2         # … scale 4 (w forms)
imm UOFF3   u 14:3         # … scale 8 (x forms)
imm SIMM9   s 8:0          # ldur/stur, pre/post-index: imm9
imm PAIR2   s 8:2          # ldp/stp w: imm7 << 2
imm PAIR3   s 9:3          # ldp/stp x: imm7 << 3
```

## Classes

The class column says what an instruction is to an engine, as a word and its
parameters: `load 4 u excl`, `alui add`, `cond csel`. The toolkit's disassembler
reads it to choose registers and memory operands; otherwise it is data. The
table is the list of them.

## Adding an instruction

1. Add its row (and an `imm` line if its immediate is new). Verify the
   pattern against the real encoding: assemble the instruction with
   `clang --target=aarch64-linux-gnu` and compare with `llvm-objdump -d`
   (see `tests/golden.nu`).
2. Put the row at the end: operations are numbered by their place, and the
   `arm64-emulator` package picks by ranges of numbers.
3. Generate, and run the tests.
