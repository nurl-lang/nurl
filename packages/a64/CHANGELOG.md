# Changelog

## [0.1.1] — 2026-12-28

Requires NURL 0.106.0.

### Fixed

- `adds` (and `cmn`) of 32 bits with an extended register, `adds.ext.w`, was not
  in the table: such a word decoded to no operation.

## [0.1.0] — 2026-12-28

Requires NURL 0.106.0.

### Added

- The instruction table `isa/a64.isa` — 522 rows — and
  `tools/gen.nu`, the generator that turns it into `src/gen/`: the
  operation numbers and per-operation facts (`ops.nu`), the immediate
  extract/insert accessors (`imm.nu`), the decoder (`decode.nu`), the
  encoder (`encode.nu`) and the disassembler's tables
  (`disasm_tables.nu`). The generator verifies the table itself:
  pattern widths, regular field places, immediate-format consistency,
  distinct operation names, pairwise disjoint rows.
- The toolkit API in `src/a64.nu`: `a64_decode`, `a64_encode`,
  `a64_disasm` (handwritten text formatting in `src/disasm.nu`, driven
  by the generated tables), `a64_imm_extract`/`a64_imm_insert`, the
  register-field accessors `a64_rd`/`a64_rn`/`a64_rm`/`a64_ra`, and the
  `a64_op_*` facts. Aliases llvm prints are reproduced: `cmp`/`cmn`,
  `mov`, `movk`, `mul`/`mneg`, `cset`, `ret`, `b.<cond>`, and the
  bitfield `lsl`/`lsr`/`asr`/`ubfx`/`ubfiz`/`sbfx`/`sbfiz` forms.
- Coverage: the integer instructions, loads and stores in every addressing
  mode, branches, the system instructions glibc and libcrypto use, vectors and
  floating point: what a program may use of Armv8.0. The README
  says what is missing.
- Tests: `tests/roundtrip.nu` (every ground-truth word decodes and
  re-encodes bit-identical; every row reachable) and `tests/golden.nu`
  (disassembly diffed against llvm-objdump), over
  `tests/ground_truth.txt` assembled from `tests/ref.s`; `gen --check`
  verifies `src/gen/` matches the table.
