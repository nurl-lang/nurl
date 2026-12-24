// match_statement_value_unused.nu — a `??` over an integer or a `b` whose value
// nobody uses is a statement, whatever its arms give, and may leave arms out: a
// block's statement, the last one of a block nobody reads, a bare arm. What an
// arm made is released on the runs that made it. (AGORA-1769)

$ `stdlib/core/string.nu`

@ act i n → i { ( nurl_println_int n ) ^ n }

@ mk i n → String { ^ ( string_from ( nurl_str_int n ) ) }

@ last i n → v { ?? n { 1 → ( act 10 ) } }

@ dropped i n → v {
    ?? n { 1 → ( mk 1 ) }
    ?? n { 1 → { ( mk 2 ) } 2 → { ( mk 3 ) } }
    ? > n 0 { ?? n { 1 → ( mk 4 ) } } { ( mk 5 ) }
    ? > n 0 ?? n { 1 → ( mk 6 ) } ( mk 7 )
}

@ inside i n → i {
    : i y { ?? n { 1 → ( act 20 ) } 5 }
    ? > n 0 { ?? n { 1 → ( act 21 ) } } { ( act 22 ) }
    ? > n 0 ?? n { 1 → ( act 23 ) } ( act 24 )
    ?? n { 1 → ?? n { 2 → ( act 25 ) } _ → ( act 26 ) }
    { ?? n { 1 → ( act 27 ) } }
    : ( @ v ) c \ → v { ?? n { 1 → ( act 28 ) } }
    ( c )
    : ~ i k 0
    ~ < k 2 { = k + k 1 ?? k { 1 → ( act 29 ) } }
    ^ y
}

@ main → i {
    ( last 1 ) ( last 2 )
    : ~ i k 0
    ~ < k 4 { ( dropped k ) = k + k 1 }
    ( nurl_println_int ( inside 1 ) )
    ( nurl_println_int ( inside 0 ) )
    ?? 1 { 1 → ( act 30 ) }
    ^ 0
}
