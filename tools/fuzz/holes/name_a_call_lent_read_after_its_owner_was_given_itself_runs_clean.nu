// name_a_call_lent_read_after_its_owner_was_given_itself_runs_clean: `: ?H k ( idoh s )  = s s  ( us k )  ( eat s )`: `k` reads what `s` holds, and `s` owns it.
// Twin: with `= s s` the checker and the generated code did not agree on which of the two owns the value. Reading `k` first is right.
// AGORA-1914. ASan: clean.
// map: §7.6 | A2 | runs-clean | - | a value given to itself keeps what it lends lent
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `a text long enough for the heap` ) } } }

@ us ? H x → i { ^ ?? x { T h → + . h n ( string_len . h t ) F → 0 } }

@ idoh ? H x → ?H { ^ x }

@ eat sink ? H x → i { ^ ( us x ) }

@ main → i {
    : ~ ? H s ( mk 1 )
    : ?H k ( idoh s )
    = s s
    ( nurl_println_int ( us k ) )
    ( nurl_println_int ( eat s ) )
    ^ 0
}
