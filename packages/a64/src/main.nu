// src/main.nu — the package is a library; this main exists so
// `nurlpkg build` compiles the whole toolkit and runs a small self-check
// of the generated decoder, encoder and the disassembler.

$ `a64.nu`
$ `stdlib/core/string.nu`

@ main → i {
    // add x0, x1, #5 — the first word of tests/ground_truth.txt
    : i word 0x91001420
    : i op ( a64_decode word )
    ? != op OP_ADD {
        ( nurl_eprintln `a64: self-check failed: 0x91001420 did not decode to OP_ADD` )
        ^ 1
    } {}
    : i back ( a64_encode op ( a64_rd word ) ( a64_rn word ) ( a64_rm word ) ( a64_ra word ) 0 ( a64_imm_extract ( a64_op_immfmt op ) word ) )
    ? != back word {
        ( nurl_eprintln `a64: self-check failed: re-encode differs` )
        ^ 1
    } {}
    : String text ( a64_disasm word 0 )
    ? ! ( string_eq text ( string_from `add x0, x1, #0x5` ) ) {
        ( nurl_eprintln `a64: self-check failed: disassembly differs` )
        ^ 1
    } {}
    ( nurl_println `a64: self-check ok` )
    ^ 0
}
