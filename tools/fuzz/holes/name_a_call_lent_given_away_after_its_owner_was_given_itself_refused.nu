// name_a_call_lent_given_away_after_its_owner_was_given_itself_refused: `: ?H k ? c ( idoh s ) ( mk 5 )  = s s  ( eat k )`: `= s s` gives `s` no new value.
// Closed: the checker took it for one, made `k` the owner of the old value, and `k` and `s` both released it. Without `= s s` it was refused.
// AGORA-1914. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a value given to itself is no new one: a name it was lent to owns nothing more
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `a text long enough for the heap` ) } } }

@ us ? H x → i { ^ ?? x { T h → + . h n ( string_len . h t ) F → 0 } }

@ idoh ? H x → ?H { ^ x }

@ eat sink ? H x → i { ^ ( us x ) }

@ f b c → i {
    : ~ ? H s ( mk 1 )
    : ?H k ? c ( idoh s ) ( mk 5 )
    = s s
    ^ ( eat k )
}

@ main → i {
    ( nurl_println_int ( f T ) )
    ( nurl_println_int ( f F ) )
    ^ 0
}
