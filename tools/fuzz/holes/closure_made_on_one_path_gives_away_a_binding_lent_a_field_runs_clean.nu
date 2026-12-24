// closure_made_on_one_path_gives_away_a_binding_lent_a_field_runs_clean: `: ~ String z . h s  ? c { : g \ → i { … ( eat z ) … } } {}  ( eat z )`
// Before the fix the binding was taken for the owner of its value on the path that made no closure too: `eat` released the field, and `h` again.
// map: §7.5 | A1 | runs-clean | - | AGORA-1507: the binding owns a copy where the closure is made, and its flag says on which paths
// check: default-build (a stop at run time is an exit of 134)

$ `stdlib/core/string.nu`

: H { String s i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ t b c → i {
    : H h @ H { ( mk 1 ) 1 }
    : ~ String z . h s
    : ~ i r 0
    ? c {
        : ( @ i ) g \ → i { : i n ( eat z ) = z ( mk 333 ) ^ n }
        = r ( g )
    } {}
    = r + r ( eat z )
    ^ + r ( string_len . h s )
}

@ main → i {
    ( nurl_println_int ( t T ) )
    ( nurl_println_int ( t F ) )
    ^ 0
}
