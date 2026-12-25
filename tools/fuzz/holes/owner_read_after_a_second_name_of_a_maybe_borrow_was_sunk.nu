// owner_read_after_a_second_name_of_a_maybe_borrow_was_sunk: `a` holds `o`'s value
// on some runs, `z` is `a` under another name. A `sink` takes `z`, and `o`'s value
// with it on those runs: `o` is moved on some paths.
// map: §2.2 | A2 | rejected | - | `a` itself was followed, not `z`: `o` read after its destructor ran (AGORA-1503)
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
    : i r ( eat z )
    ^ + r ( see o )
}

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
