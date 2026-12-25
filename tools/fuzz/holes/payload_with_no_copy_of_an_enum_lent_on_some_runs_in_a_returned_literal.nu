// payload_with_no_copy_of_an_enum_lent_on_some_runs_in_a_returned_literal: `?? ( pick v c ) { One a → { ^ @ E { a 1 } } … }`, `pick` handing back an element of `v` or an enum of its own: the function answered "lent" on both runs, and the enum of its own was released before the caller read the literal.
// Refused: a literal has no flag for one field.
// map: §7.6 | A2 | rejected | - | AGORA-1806, AGORA-1774
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

: E { K k i z }

: | W { Non One K }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ mw i n → W { ^ @ W { One ( mk n ) } }

@ pick ( Vec W ) v b c → W {
    ? c { ^ ( vec_at [W] v 0 ) } {}
    ^ ( mw 2 )
}

@ q ( Vec W ) v b c → E {
    ?? ( pick v c ) { One a → { ^ @ E { a 1 } } _ → {} }
    ^ @ E { ( mk 9 ) 0 }
}

@ main → i {
    : ( Vec W ) v ( vec_new [W] )
    ( vec_push [W] v ( mw 1 ) )
    : E e ( q v F )
    ( nurl_println ( string_data . . e k t ) )
    ^ 0
}
