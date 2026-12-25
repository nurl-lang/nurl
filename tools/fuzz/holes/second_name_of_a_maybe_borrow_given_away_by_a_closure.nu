// second_name_of_a_maybe_borrow_given_away_by_a_closure: `a` holds `o`'s value on
// some runs, `z` is `a` under another name, and a closure gives `z` away: it would
// be released twice there.
// map: §2.2, §7.5 | A2 | rejected | - | `a` itself was refused there; `z` was let through, and the closure stopped with a panic (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ f b c → i {
    : ~ H o ( mk 1 )
    : ~ H a o
    ? c { = a ( mk 2 ) } {}
    : H z a
    : ( @ i ) g \ → i { ^ ( eat z ) }
    ^ ( g )
}

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
