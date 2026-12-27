// field_of_a_literal_that_owns_two_handed_back_by_a_call_refused: `( us ( fst @ P { ( mk 1 ) ( mk 2 ) } ) )`, `fst` hands back the first field: the second one is nobody's.
// Closed: the literal went into the result, and its second field was released by nobody.
// AGORA-1921. ASan: leak.
// map: §7.6 | A2 | rejected | - | a literal that a call hands a part of back is bound to a name first, where it owns more than that part
$ `stdlib/core/string.nu`

: H { i n String t }

: P { H a H b }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mko i n → ?H { ^ @ ?H { T ( mk n ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ uso ? H x → i { ^ ?? x { T h → ( us h ) F → 0 } }

@ fst P x → H { ^ . x a }

@ main → i {
    ( nurl_println_int ( us ( fst @ P { ( mk 1 ) ( mk 2 ) } ) ) )
    ^ 0
}
