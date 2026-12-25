// payload_of_an_option_a_call_lends_on_some_runs_read_runs_clean: the payload of an option that a call lends whole on some runs, matched without a name and only read - in the arm, by a join beside a fresh value, and beside a `: ~` given it: each value is released once, by `w` where the option is `w`'s.
// map: §7.6 | A2 | runs-clean | - | AGORA-1832
$ `stdlib/core/string.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ look K h → i { ^ + . h n ( string_len . h t ) }

@ pick ? K w b c → ?K { ? c { ^ w } {} ^ @ ?K { T ( mk 2 ) } }

@ arm b c → i {
    : ?K w @ ?K { T ( mk 1 ) }
    ?? ( pick w c ) { T e → { ^ + ( look e ) ( look e ) } F → {} }
    ^ 0
}

@ join b c b d → i {
    : ?K w @ ?K { T ( mk 1 ) }
    : K y ?? ( pick w c ) { T e → e F → ( mk 7 ) }
    : K z ? d ( mk 5 ) ?? ( pick w c ) { T e → { ( nurl_println_int 0 ) e } F → ( mk 8 ) }
    ^ + ( look y ) ( look z )
}

@ main → i {
    ( nurl_println_int + ( arm T ) ( arm F ) )
    ( nurl_println_int + ( join T T ) ( join T F ) )
    ( nurl_println_int + ( join F T ) ( join F F ) )
    ^ 0
}
