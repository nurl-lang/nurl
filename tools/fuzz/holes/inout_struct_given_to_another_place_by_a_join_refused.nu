// inout_struct_given_to_another_place_by_a_join_refused: `: H x ? c p q  = p x`, p and q `inout` structs with a destructor.
// Closed: on the run that took q, its value was put into p's place and left in its own.
// map: §7.6 | A2 | rejected | - | the value of an `inout` parameter whose place cannot be left empty, put into another place through a join
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int + . h n ( string_len . h t ) ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ put b c inout H p inout H q → v {
    : H x ? c p q
    = p x
}

@ main → i {
    : ~ H a ( mk 1 )
    : ~ H b ( mk 2 )
    ( put F a b )
    ( nurl_println_int + . a n . b n )
    ^ 0
}
