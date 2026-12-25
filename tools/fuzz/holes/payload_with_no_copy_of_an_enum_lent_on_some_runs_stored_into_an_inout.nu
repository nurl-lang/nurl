// payload_with_no_copy_of_an_enum_lent_on_some_runs_stored_into_an_inout: `?? ( pick v c ) { One a → { = o a } … }`, `o` an `inout` parameter and `pick` handing back an element of `v` or an enum of its own: the caller's binding and `v` both released the element.
// Refused: the caller's binding owns what it is given, on every run.
// map: §2.4, §7.6 | A2 | rejected | - | AGORA-1806, AGORA-1774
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

@ q ( Vec W ) v b c inout K o → v { ?? ( pick v c ) { One a → { = o a } _ → {} } }

@ main → i {
    : ( Vec W ) v ( vec_new [W] )
    ( vec_push [W] v ( mw 1 ) )
    : ~ K z ( mk 5 )
    ( q v T z )
    ( nurl_println_int . z n )
    ^ 0
}
