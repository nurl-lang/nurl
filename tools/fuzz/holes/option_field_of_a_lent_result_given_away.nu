// option_field_of_a_lent_result_given_away: an option read out of a field of what a call lends, `: ?String s . ( vec_at [Item] v 0 ) note`, and given to a `sink`, was the element's own: the Vec released it again.
// The `sink` gets a copy, and an `inout` parameter given such a field does too.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: an option field of what a call lends, given to a `sink` and to an `inout` parameter
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Item { i n ? String note }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ size sink ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ items → ( Vec Item ) {
    : ( Vec Item ) v ( vec_new [Item] )
    ( vec_push [Item] v @ Item { 1 @ ?String { T ( txt ) } } )
    ^ v
}

@ given → i { : ( Vec Item ) v ( items ) : ?String s . ( vec_at [Item] v 0 ) note ^ ( size s ) }

@ set inout ? String o → v { : ( Vec Item ) v ( items ) = o . ( vec_at [Item] v 0 ) note }

@ main → i {
    ( nurl_println_int ( given ) )
    : ~ ? String o @ ?String { F }
    ( set o )
    ( nurl_println_int ( size o ) )
    ^ 0
}
