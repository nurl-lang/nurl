// A type parameter that is a result only may be `v`: `!v String` is what a
// check hands back, and a generic error helper is asked for it (AGORA-1380).
$ `stdlib/core/string.nu`

@ fail [A] s what → !A String { ^ @ !A String { F ( string_from what ) } }

@ check i n → !v String {
    ? > n 3 { ^ ( fail [v] `too many` ) } {}
    ^ @ !v String { T }
}

@ parse i n → !i String {
    \ ( check n )
    ? == n 2 { ^ ( fail [i] `two` ) } {}
    ^ @ !i String { T * n 10 }
}

@ run [A] ( @ A ) f → A { ^ ( f ) }

@ shown i n → v { ?? ( parse n ) { T x → ( nurl_println_int x ) F e → ( nurl_println ( string_data e ) ) } }

@ main → i {
    ( shown 1 )
    ( shown 2 )
    ( shown 5 )
    ( run [v] \ → v { ( nurl_println `ran` ) } )
    ^ - ( run [i] \ → i { ^ 7 } ) 7
}
