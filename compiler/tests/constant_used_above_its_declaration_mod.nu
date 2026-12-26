// fixture: module; imported by constant_used_above_its_declaration; it reads
// that file's constants, and its own, all declared further on.
$ `compiler/tests/constant_used_above_its_declaration.nu`

@ mod_reads → i {
    ? > QUARTER # f32 0.2 { ^ + + MOD_LAST # i BYTE DAY } {}
    ^ 0
}

: i MOD_LAST + 1 K
