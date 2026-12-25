// payload_of_an_option_a_call_lends_on_some_runs_joined_and_kept: the payload of an option that a call lends whole on some runs, bound by a join beside a fresh value and pushed into a Vec: on the runs the option is `w`'s, `w` and the Vec release the same value.
// Refused, as it is with a name on the option.
// map: §7.6 | A2 | rejected | - | AGORA-1832
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ pick ? K w b c → ?K { ? c { ^ w } {} ^ @ ?K { T ( mk 2 ) } }

@ q b c → i {
    : ?K w @ ?K { T ( mk 1 ) }
    : K y ?? ( pick w c ) { T e → e F → ( mk 7 ) }
    : ~ ( Vec K ) v ( vec_new [K] )
    ( vec_push [K] v y )
    ^ # i ( vec_len [K] v )
}

@ main → i { ( nurl_println_int ( q T ) ) ( nurl_println_int ( q F ) ) ^ 0 }
