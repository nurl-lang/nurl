// inout_struct_of_a_join_pushed_by_a_mutable_name_refused: `: H x ? d p ( mk 4 )  : ~ H z x`, p an `inout` struct with a destructor, then `( vec_push [H] v z )`.
// Closed: where the join took the place, the Vec and the caller's binding both owned the value.
// map: §7.6 | A2 | rejected | - | a second name of what a join borrows on some runs, stored: it is that value, and has no copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int + . h n ( string_len . h t ) ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ keep b d inout H p → i {
    : H x ? d p ( mk 4 )
    : ~ H z x
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v z )
    ^ ( vec_len [H] v )
}

@ main → i {
    : ~ H a ( mk 1 )
    ( nurl_println_int ( keep T a ) )
    ^ 0
}
