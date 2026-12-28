// src/a64.nu — the a64 toolkit: everything tools/gen.nu generates from
// isa/a64.isa, plus the handwritten disassembler.
//
//   a64_decode  word → op number (-1 unknown)      (gen/decode.nu)
//   a64_encode  op rd rn rm ra c imm → word         (gen/encode.nu)
//   a64_op_*    per-operation facts                 (gen/ops.nu)
//   a64_imm_*   immediate extract/insert            (gen/imm.nu)
//   a64_rd/rn/rm/ra  register fields of a word     (gen/imm.nu)
//   a64_disasm  word pc → text                      (disasm.nu)

$ `gen/ops.nu`
$ `gen/imm.nu`
$ `gen/decode.nu`
$ `gen/encode.nu`
$ `gen/disasm_tables.nu`
$ `disasm.nu`
