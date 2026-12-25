// second_name_of_a_maybe_borrow_kept_by_a_closure_handed_back: `a` holds `o`'s value on
// some runs, `z` is `a` under another name, and the closure handed back holds `z`:
// `o` is released on the way out.
// map: §2.2, §7.5 | A2 | rejected | - | the environment owned `z` by the flag of the name alone: use after free (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ mkf b c → ( @ i ) {
    : ~ H o ( mk 1 )
    : ~ H a o
    ? c { = a ( mk 2 ) } {}
    : H z a
    ^ \ → i { ^ ( see z ) }
}

@ f b c → i { : ( @ i ) g ( mkf c ) ^ ( g ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
