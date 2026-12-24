// element_with_a_destructor_from_a_getter_handed_to_a_sink: the payload of `vec_get` was taken out of its slot, which was left all zeros, and the Vec ran the element type's destructor on them: once more than values were made (AGORA-1489).
// Closed: such an element stays where it is, as a `~` loop's does (`et_slot_no_empty`); vec_remove and vec_pop hand it over.
// map: §7.6 | A2 | rejected | - | an element whose emptied slot would run a destructor, handed to a `sink`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mkh 1 ) )
    ( nurl_println_int ?? ( vec_get [H] v 0 ) { T x → ( eat x ) F → 0 } )
    ^ 0
}
