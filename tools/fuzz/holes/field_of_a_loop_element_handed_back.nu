// field_of_a_loop_element_handed_back: a literal holding a field of a loop's element, `~ e v { ^ @ Named { . e name } }`, `v` a local, handed back what `v`'s drop released.
// The literal gets a copy of the field.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a field of a `~` loop's element, returned in a literal
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Item { i n String name }
: Named { String name }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ named → Named {
    : ( Vec Item ) v ( vec_new [Item] )
    ( vec_push [Item] v @ Item { 1 ( txt ) } )
    ~ e v { ^ @ Named { . e name } }
    ^ @ Named { ( string_new ) }
}

@ main → i { : Named r ( named ) ( nurl_println_int ( string_len . r name ) ) ^ 0 }
