// payload_of_an_option_lent_on_some_runs_given_to_a_sink: `: ?H o ( pick v c )  ?? o { T x → { ( eat x ) } … }`, H with a `% Drop`, `pick` handing back an element of `v` or a value of its own: the callee released the element, and `v` released it again.
// Refused: on the runs `o` is lent, `x` is.
// map: §7.6 | A2 | rejected | - | AGORA-1774: a part of a value lent on some runs is lent on those runs
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: B { H h i z }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ pick ( Vec H ) v b c → ?H {
    ? c { ^ ( vec_get [H] v 0 ) } {}
    ^ @ ?H { T ( mk 2 ) }
}

@ eat sink H h → v { ( nurl_println_int . h n ) }

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mk 1 ) )
    : ?H o ( pick v T )
    ?? o { T x → { ( eat x ) } F → {} }
    ^ 0
}
