# a64: AArch64 machine code, one table for all of it

For whoever generates or reads A64 code in NURL: an emulator, a JIT, a
binary translator, an assembler. `isa/a64.isa` is the only place an
instruction is written down — its encoding, operands and class — and
`tools/gen.nu` generates everything else from it: the decoder, the
encoder, the disassembler's tables and the immediate accessors. Nothing
under `src/gen/` is written by hand. The package is safe NURL throughout;
the handwritten part is the disassembler's text formatting
(`src/disasm.nu`).

```toml
[dependencies]
a64 = "^0.1"
```

```nurl
$ `deps/a64/src/a64.nu`

// add x0, x1, #5 — decode, look at the fields, encode it back
: i word 0x91001420
: i op ( a64_decode word )                     // OP_ADD
: i rd ( a64_rd word )                         // 0
: i back ( a64_encode op rd ( a64_rn word ) ( a64_rm word ) ( a64_ra word ) 0 ( a64_imm_extract ( a64_op_immfmt op ) word ) )
: String text ( a64_disasm word 0 )             // "add x0, x1, #0x5"
```

## The API

| Call | |
| --- | --- |
| `( a64_decode word )` → `i` | the operation number `OP_…`, or -1 when the word matches no row |
| `( a64_encode op rd rn rm ra c imm )` → `i` | the inverse: operation number, register fields, condition, immediate → instruction word; -1 for a bad op |
| `( a64_disasm word pc )` → `String` | the instruction as text; unknown words print as `.word 0x…`. The common forms read as llvm-objdump prints them, aliases included (`cmp`, `mov`, `mul`, `cset`, `ret`, the bitfield shifts); see [Limits](#limits) for those that do not |
| `( a64_imm_extract fmt word )`, `( a64_imm_insert fmt imm )` → `i` | read an immediate out of a word / put one in, by its format number `IMMF_…`; signed formats sign-extend |
| `( a64_rd word )`, `( a64_rn word )`, `( a64_rm word )`, `( a64_ra word )` → `i` | the register fields, at their regular A64 places in every row that has them |
| `( a64_op_name op )`, `( a64_op_class op )`, `( a64_op_mask op )`, `( a64_op_match op )`, `( a64_op_immfmt op )`, `( a64_op_cshift op )`, `( a64_op_fields op )`, `( a64_op_operands op )` | the per-operation facts the generator wrote from the table |

Operation numbers are `OP_…`, 0 to `OP_COUNT` - 1 in the order of the table's
522 rows, and immediate formats `IMMF_…`. Register 31 is context-
dependent in A64; the toolkit only extracts fields — what 31 means (SP
or ZR) is the engine's rule, and the disassembler follows llvm's
conventions per class.

## How it is built

`isa/a64.isa` holds one row per encoding: name, 32-character pattern
(MSB first; `0`/`1` fixed bits, `d`/`n`/`m`/`a`/`c` register and
condition fields, `i` immediate), immediate format, operand string and
class. Sub-fields that are not registers, condition or the main
immediate — shift types, scale bits, index modes — are fixed bits, one
row per variant. [docs/ISA_TABLE.md](docs/ISA_TABLE.md) specifies the
format and how to add an instruction.

After editing the table:

```
nurl tools/gen.nu        # build the generator
./tools/gen .            # write src/gen/ from isa/a64.isa
./tools/gen . --check    # exit 1 when src/gen/ is not what the table says
```

The generator also verifies the table itself: every pattern is 32 bits,
register and condition fields sit at their regular A64 positions, each
immediate format's bits sit at one place in every row that names it, row
names map to distinct `OP_` constants, and no two rows' mask/match agree
on their shared fixed bits — so the flat decode chain is unambiguous.

## Coverage

522 rows:

- integer arithmetic and logic with immediate, shifted and extended registers,
  in both widths; bitfields, multiplication, division, carry, conditional select
  and compare
- branches; loads and stores in every addressing mode, pairs, literals,
  exclusive, acquire and release
- the system registers, hints and barriers that glibc and libcrypto use
- vectors: loads and stores, permutations, table lookup, copies, shifts, and the
  integer operations of the classes "three same", "three different", "two
  registers" and "across lanes"
- floating point: all of Armv8.0's

Not there: LSE atomics and what else came after Armv8.0, SVE, the cryptographic
instructions, and most system registers.

## Limits

- **Reserved words.** A row says which bits are fixed, not which values of a
  field are allowed. Some words that the architecture reserves decode,
  therefore, such as a 32-bit `add` with a shift by 33.
- **Families in one row.** Most vector and floating-point operations share a row by
  class (`neon.3same`, `fp.two`, …). `a64_decode` says which class it is; the
  caller reads the rest from the word.
- **The disassembler** prints the forms of `tests/ref.s` as LLVM does. Among the
  others some differ: not every alias is chosen (`subs xzr, …` for `cmp`),
  vector classes print the name of the row and the numbers of their registers,
  and a branch to before address 0 is a negative number. Of random words of
  every row, two in three print the same as `llvm-objdump` prints; most of the
  rest are vector classes and reserved words.

## Tests

`nurlpkg test` runs two suites over `tests/ground_truth.txt` — the
llvm-objdump disassembly of `tests/ref.s`, assembled with
`clang --target=aarch64-linux-gnu`:

- `tests/roundtrip.nu` decodes every ground-truth word, re-encodes it
  from the extracted fields and checks the word comes back
  bit-identical; then checks every one of the table's rows is
  reachable: a word built from its match bits and fields decodes back
  to it and round-trips.
- `tests/golden.nu` disassembles every ground-truth word with
  `a64_disasm` and diffs the text against llvm's output (whitespace
  normalised, llvm's `// =…` comments and `<symbol>` annotations
  stripped).

`./tools/gen . --check` verifies `src/gen/` matches the table; the
package's `main` is a small self-check of all three.
