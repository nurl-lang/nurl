// AGORA-2030: a payload that a `match` lends out of a call's lent option handed
// back on one path, a fresh enum on the other (packages/agora's _gh_obj). The core
// IR says that such a function answers per call, as its compiled code does.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | J { Nul Num i Str String }

@ nul → J { ^ @ J { Nul } }

@ at ( Vec J ) v i k → J { ?? ( vec_get [J] v k ) { T x → { ^ x } F → {} } ^ ( nul ) }

@ len J j → i { ^ ?? j { Str s → ( string_len s ) _ → 0 } }

@ main → i {
    : ( Vec J ) v ( vec_new [J] )
    ( vec_push [J] v @ J { Str ( string_from `abc` ) } )
    : J a ( at v 0 )
    : J b ( at v 5 )
    ^ - + ( len a ) ( len b ) 3
}
