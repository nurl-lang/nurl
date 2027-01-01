// AGORA-2252: the name borrows the field: read after the struct got another
// value, so no certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Block { ( Vec String ) lines i n }

@ mk → Block { ^ @ Block { ( vec_new [String] ) 1 } }

@ main → i {
    : ~ Block b ( mk )
    : ( Vec String ) l . b lines
    = b ( mk )
    ^ ( vec_len [String] l )
}
