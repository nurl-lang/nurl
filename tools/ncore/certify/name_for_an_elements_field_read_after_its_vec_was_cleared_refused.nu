// AGORA-2252: the name borrows the element's field: read after the Vec that held
// the element was cleared, so no certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Block { ( Vec String ) lines i n }

@ main → i {
    : ( Vec Block ) v ( vec_new [Block] )
    ( vec_push [Block] v @ Block { ( vec_new [String] ) 1 } )
    : ( Vec String ) l . ( vec_at [Block] v 0 ) lines
    ( vec_clear [Block] v )
    ^ ( vec_len [String] l )
}
