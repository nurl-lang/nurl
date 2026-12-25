// payload_of_an_option_lent_on_some_runs_bound_and_pushed: `: H y ?? o { T x → x F → ( mk 7 ) }  ( vec_push [H] w y )`, `o` lent on some runs: the binding was said to own its value on every run.
// Refused, as a push of what the call lends itself is.
// map: §7.6 | A2 | rejected | - | AGORA-1774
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

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mk 1 ) )
    : ( Vec H ) w ( vec_new [H] )
    : ?H o ( pick v T )
    : H y ?? o { T x → x F → ( mk 7 ) }
    ( vec_push [H] w y )
    ^ 0
}
