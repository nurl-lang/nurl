// AGORA-2252: a Vec cleared through a name for the field is the field cleared:
// an element of it read after that, so no certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Block { ( Vec String ) lines i n }

@ main → i {
    : Block b @ Block { ( vec_new [String] ) 1 }
    ( vec_push [String] . b lines ( string_from `some longer text, on the heap` ) )
    : ( Vec String ) l . b lines
    : String x ( vec_at [String] . b lines 0 )
    ( vec_clear [String] l )
    ^ - ( string_len x ) 29
}
