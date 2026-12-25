// payload_of_an_option_a_call_lends_on_some_runs_given_to_a_sink: an option that a call lends whole on some runs, matched without a name, its payload with no copy given to a `sink`: on the runs the option is `w`'s, `w` releases the same value.
// Refused, as it is with a name on the option. A push, a literal, a field and an `inout` place are refused the same.
// map: §7.6 | A2 | rejected | - | AGORA-1832
$ `stdlib/core/string.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ eat sink K h → i { ^ . h n }

@ pick ? K w b c → ?K { ? c { ^ w } {} ^ @ ?K { T ( mk 2 ) } }

@ q b c → i {
    : ?K w @ ?K { T ( mk 1 ) }
    ?? ( pick w c ) { T e → { ^ ( eat e ) } F → {} }
    ^ 0
}

@ main → i { ( nurl_println_int ( q T ) ) ( nurl_println_int ( q F ) ) ^ 0 }
