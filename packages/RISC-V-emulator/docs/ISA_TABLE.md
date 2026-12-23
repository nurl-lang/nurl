# The instruction table

`isa/rv64gc.isa` lists every instruction the emulator knows, one row each.
Its header describes the columns. `tools/gen.nu` reads it together with
`isa/interp.tmpl` and writes `src/gen/`:

| File | Holds |
| --- | --- |
| `ops.nu` | the operation numbers `OP_…`, the classes `CL_…`, their named parameters `P_…`, and per operation its class, parameters, registers, immediate format, encoding and name |
| `imm.nu` | reading each immediate format out of an instruction and putting it into one |
| `decode.nu` | `isa_decode`, a decision tree whose every leaf compares all fixed bits, and `isa_expand`, which turns a compressed instruction into the one it stands for |
| `exec.nu` | the interpreter's loop |
| `exec_codes.nu` | the dispatch codes of the forms with an arm of their own |

After a change:

```
nurl.sh tools/gen.nu gen && ./gen .   # write src/gen/
./gen . --check                       # what the tests do
```

## Classes

The class says what an instruction is to an engine. The interpreter has one
arm per class in `isa/interp.tmpl`; a class that computes a value takes the
expression from the table's last column.

| Class | Parameters | Meaning |
| --- | --- | --- |
| `const`, `pcrel` | | rd ← the immediate; rd ← pc + the immediate |
| `alu`, `aluw`, `alui`, `aluwi` | operation | rd ← an expression of rs1 and rs2, or of rs1 and the immediate; `w` works on 32 bits |
| `mul`, `div`, `rem`, and with `w` | variant | the same, for the M extension |
| `load` | bytes, `s` or `u` | rd ← memory, sign- or zero-extended |
| `store` | bytes | memory ← rs2 |
| `branch` | condition | jump when the expression holds |
| `jal`, `jalr` | | jump and link |
| `lr`, `sc` | bytes | load reserved, store conditional |
| `amo` | bytes, operation | rd ← what memory held (x), sign-extended; memory ← an expression of x and rs2 (y) |
| `csr`, `csri` | `rw`, `rs`, `rc` | read and write a control register |
| `fence`, `fence_i`, `ecall`, `ebreak` | | |
| `fload`, `fstore` | bytes | a floating-point register and memory |
| `fop`, `fsqrt`, `fma` | bytes, operation | arithmetic, rounded by the instruction's mode |
| `fsgn`, `fminmax`, `fcmp`, `fclass` | bytes, operation | the operations that do not round |
| `fcvt_if`, `fcvt_fi`, `fcvt_ff` | bytes, integer kind | conversions to an integer, from one, between formats |
| `fmv_xf`, `fmv_fx` | bytes | bits between the register files |

A class whose name starts with `f` (the fences apart) needs the
floating-point unit: it is illegal while that is off.

## Adding an instruction

1. Add its row. If its immediate is encoded in a way no `imm` line
   describes, add that line.
2. If its class exists, that is all. A new class needs an arm in
   `isa/interp.tmpl`.
3. Generate, and record the golden programs again (`tests/golden.sh`): the
   random test programs draw from the table, so they now use the new
   instruction.

## Interpreter records

A decoded instruction is two words. The first holds the dispatch code (bits
0 to 15), rd (16), rs1 (24), rs2 (32), rs3 (40), the rounding mode (45) and
the length in bytes (48); the second is the immediate. A dispatch code is an
operation number, or one of the forms that have their own arm: an
instruction two bytes long, so that every arm advances by a constant, and a
jump whose target is on another page.
