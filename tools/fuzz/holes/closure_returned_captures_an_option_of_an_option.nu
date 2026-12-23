// closure_returned_captures_an_option_of_an_option: agora #463 — `: ??String x …  ^ \ → i { ?? x { … } }`
// Closed: refused at first, since the closure could not be given a copy of an option of an option (agora #463); such an option has one now, and the closure is given it (AGORA-1493).
// main: heap-use-after-free (base 8a2afbc3).
// map: §7.5 | A2 | runs-clean | - | agora #463: `: ??String x …  ^ \ → i { ?? x { … } }`
$ `stdlib/core/string.nu`

@ cap → ( @ i ) {
    : ?? String x @ ?? String { T @ ?String { T ( string_from `a nested value long enough for the heap` ) } }
    ^ \ → i { ?? x { T y → { ?? y { T s → { ^ ( string_len s ) } F → { ^ 1 } } } F → { ^ 0 } } }
}

@ main → i {
    : ( @ i ) c ( cap )
    ( nurl_println_int ( c ) )
    ^ 0
}
