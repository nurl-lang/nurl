// diag_enum_without_a_copy_lent_back.nu — an enum whose payload has a `% Drop`
// has no copy. `( eat ( id ? c a ( mk 2 ) ) )`, with `id` handing back its
// parameter, takes over what `a` still owns on some runs, and is refused.
// `= c ( id c )` gives `c` its own value back, and compiles. (AGORA-1487)

$ `stdlib/core/string.nu`

: ~ i g_open 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_open - g_open 1 } }

: | G { Full H Bare i }

@ mk i n → G { = g_open + g_open 1 ^ @ G { Full @ H { n ( string_from `a string on the heap` ) } } }

@ id G x → G { ^ x }

@ eat sink G x → i { ^ ?? x { Full h → ( string_len . h t ) Bare n → n } }

@ back inout G c → v { = c ( id c ) }

@ main → i {
    : ~ G a ( mk 1 )
    : i n ( eat ( id ? > ( nurl_argc ) 0 a ( mk 2 ) ) )
    = a ( mk 3 )
    ( back a )
    ( nurl_println_int + n ( eat a ) )
    ^ 0
}
