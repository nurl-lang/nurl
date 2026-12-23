// field_of_a_lent_result_handed_back: `^ . ( vec_at [Item] v 0 ) name`, `v` a local, handed back what `v`'s drop released, on its own and as the payload of an option.
// The caller gets a copy of the field.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a field of what a call lends out of a local, returned
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Item { i n String name ( Vec String ) more }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ items → ( Vec Item ) {
    : ( Vec Item ) v ( vec_new [Item] )
    : ( Vec String ) more ( vec_new [String] )
    ( vec_push [String] more ( txt ) )
    ( vec_push [Item] v @ Item { 1 ( txt ) more } )
    ^ v
}

@ name → String { : ( Vec Item ) v ( items ) ^ . ( vec_at [Item] v 0 ) name }

@ more → ?( Vec String ) { : ( Vec Item ) v ( items ) ^ @ ?( Vec String ) { T . ( vec_at [Item] v 0 ) more } }

@ main → i {
    : String n ( name )
    ( nurl_println_int ( string_len n ) )
    ?? ( more ) { T m → { ( nurl_println_int ( string_len ( vec_at [String] m 0 ) ) ) } F → {} }
    ^ 0
}
