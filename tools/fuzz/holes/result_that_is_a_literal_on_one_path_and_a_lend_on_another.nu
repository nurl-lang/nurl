// result_that_is_a_literal_on_one_path_and_a_lend_on_another: `? ! c { ^ @ R { ( mk ) } } {}  ^ ( same a )`, and `{ : R m …  ^ m }` for the first: its caller did not ask whose the result was, and the literal leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: a function that gives on one path and lends on another answers per call, however either is spelled
$ `stdlib/core/string.nu`

: R { String s i n }

@ text → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ same R a → R { ^ a }

@ literal b c R a → R { ? ! c { ^ @ R { ( text ) 7 } } {} ^ ( same a ) }

@ named b c R a → R { ? ! c { : R m @ R { ( text ) 8 } ^ m } {} ^ ( same a ) }

@ through b c R a → R { : R y @ R { ( text ) 9 } : ~ R w a ? c { = w y } {} ^ ( same w ) }

@ show R r → v { ( nurl_println_int + . r n ( string_len . r s ) ) }

@ main → i {
    : R a @ R { ( text ) 1 }
    { : R r ( literal T a ) ( show r ) }
    { : R r ( literal F a ) ( show r ) }
    { : R r ( named T a ) ( show r ) }
    { : R r ( named F a ) ( show r ) }
    { : R r ( through T a ) ( show r ) }
    { : R r ( through F a ) ( show r ) }
    ( show a )
    ^ 0
}
