// element_with_padding_taken_out_of_its_slot: a `vec_get` payload given to a `sink` empties its slot, which was found by comparing bytes; the bytes that pad `{ b ok String s }` differ from one copy to the next, so the slot was not found and the Vec released the value again.
// The slot is told by the parts of the value alone.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a `vec_get` payload of a type with padding, given to a `sink`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Flagged { b ok String s }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ flagged → Flagged { ^ @ Flagged { T ( txt ) } }

@ taken sink Flagged f → i { ^ ( string_len . f s ) }

@ main → i {
    : ( Vec Flagged ) v ( vec_new [Flagged] )
    ( vec_push [Flagged] v ( flagged ) )
    ( vec_push [Flagged] v ( flagged ) )
    ?? ( vec_get [Flagged] v 1 ) { T f → { ( nurl_println_int ( taken f ) ) } F → {} }
    ( nurl_println_int ( string_len . ( vec_at [Flagged] v 0 ) s ) )
    ^ 0
}
