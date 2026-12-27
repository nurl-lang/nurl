// inout_value_handed_on_by_a_second_name_a_block_or_a_join_is_released_once_runs_clean: the value of an `inout` parameter, stored by the end of a block or by a join's arm, or lent by a literal that goes back, for a type with a copy and for one without.
// Guard for AGORA-1868: a join of a String pushed onto a Vec emptied the caller's place and gave no copy; `{ a }` with no copy, pushed, was released again by `= a …`; `^ @ ??H { T v }` said that it lends and emptied the place as well, so nobody released the value.
// map: §7.6 | A2 | runs-clean | - | the caller's place is emptied exactly where the value left it with no copy made
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( text ) } } }

@ us ? H x → i { ^ ?? x { T q → . q n F → 0 } }

@ push_join b c inout String a → i {
    : ( Vec String ) y ( vec_new [String] )
    ( vec_push [String] y ? c a ( string_from `other` ) )
    ^ + ( string_len a ) ( string_len ( vec_at [String] y 0 ) )
}

@ push_block inout ? H a → i {
    : ( Vec ? H ) y ( vec_new [? H] )
    ( vec_push [? H] y { a } )
    = a ( mk 3 )
    ^ ( us ( vec_at [? H] y 0 ) )
}

@ wrap inout ? H a → ?? H {
    : ?H v a
    ^ @ ?? H { T v }
}

@ main → i {
    : ~ String s ( text )
    ( nurl_println_int ( push_join T s ) )
    ( nurl_println_int ( push_join F s ) )
    ( nurl_println_int ( string_len s ) )
    : ~ ? H p ( mk 1 )
    ( nurl_println_int ( push_block p ) )
    ( nurl_println_int ( us p ) )
    ( nurl_println_int ?? ( wrap p ) { T q → ( us q ) F → 0 } )
    ( nurl_println_int ( us p ) )
    ^ 0
}
