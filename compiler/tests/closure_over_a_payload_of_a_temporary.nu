// A closure made in an arm of a match on a temporary enum uses the arm's
// payload: the payload itself, another name of it, what a call lends of it, in
// a closure of the closure, and beside a binding of the same spelling. The
// enum's release flag belongs to the function around; the closure's body asked
// it, and LLVM refused the module (AGORA-1881).
$ `stdlib/core/string.nu`

: | M { V ? String W i }

: | R { G ! String i N }

@ make → M { ^ @ M { V @ ?String { T ( string_from `a text long enough for the heap` ) } } }

@ make_r → R { ^ @ R { G @ !String i { T ( string_from `a result long enough for the heap` ) } } }

@ len ? String x → i { ^ ?? x { T q → ( string_len q ) F → 0 } }

@ len_r ! String i x → i { ^ ?? x { T q → ( string_len q ) F e → e } }

@ id ? String x → ?String { ^ x }

@ direct → i { ?? ( make ) { V a → { : ( @ i ) g \ → i { ^ ( len a ) } ^ ( g ) } W a → { ^ a } } }

@ of_a_result → i { ?? ( make_r ) { G a → { : ( @ i ) g \ → i { ^ ( len_r a ) } ^ + ( g ) ( g ) } N → { ^ 0 } } }

@ named → i { ?? ( make ) { V a → { : ?String z a : ( @ i ) g \ → i { ^ ( len z ) } ^ ( g ) } W a → { ^ a } } }

@ lent → i { ?? ( make ) { V a → { : ?String z ( id a ) : ( @ i ) g \ → i { ^ ( len z ) } ^ ( g ) } W a → { ^ a } } }

@ handed_back → i {
    ?? ( make ) {
        V a → { : ( @ ?String ) g \ → ?String { ^ ( id a ) } : ?String r ( g ) ^ + ( len r ) ( len a ) }
        W a → { ^ a }
    }
}

@ nested → i { ?? ( make ) { V a → { : ( @ i ) g \ → i { : ( @ i ) h \ → i { ^ ( len a ) } ^ ( h ) } ^ ( g ) } W a → { ^ a } } }

@ matched_inside → i {
    ?? ( make ) {
        V a → { : ( @ i ) g \ → i { ?? ( make ) { V b → { ^ + ( len b ) ( len a ) } W b → { ^ b } } } ^ ( g ) }
        W a → { ^ a }
    }
}

@ of_a_binding → i { : M m ( make ) ?? m { V a → { : ( @ i ) g \ → i { ^ ( len a ) } ^ + ( g ) ( len a ) } W a → { ^ a } } }

@ main → i {
    ( nurl_println_int ( direct ) )
    ( nurl_println_int ( of_a_result ) )
    ( nurl_println_int ( named ) )
    ( nurl_println_int ( lent ) )
    ( nurl_println_int ( handed_back ) )
    ( nurl_println_int ( nested ) )
    ( nurl_println_int ( matched_inside ) )
    ( nurl_println_int ( of_a_binding ) )
    ^ 0
}
