// Closures over an arena of enums, as chaotic-showcase's parser combinators
// are: a closure type whose result is an option of a number and whose
// arguments are a struct taken `inout` and a `Vec` of an enum, and an
// enum with payloads read out of the `Vec` in place (`vec_at`, a number).
// The kernel builds the term from the core IR's words (`Cert.elab`): C.Elab
// reads these closure types and that element read as the translator does
// (AGORA-1338).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | E {
    Num i
    Neg i
}

: Cur { s text i pos }

@ adv inout Cur c → v { = . c pos + . c pos 1 }

@ ev ( Vec E ) ar i p → i {
    : E e ( vec_at [E] ar p )
    ^ ?? e {
        Num c → c
        Neg a → - 0 ( ev ar a )
    }
}

@ twice ( @ ?i inout Cur ( Vec E ) ) f → ( @ ?i inout Cur ( Vec E ) ) {
    ^ \ inout Cur c ( Vec E ) ar → ?i {
        : ?i a ( f c ar )
        ^ ?? a { T x → ( f c ar ) F → @ ?i { F } }
    }
}

@ main → i {
    : ( Vec E ) ar ( vec_new [E] )
    ( vec_push [E] ar @ E { Num 4 } )
    ( vec_push [E] ar @ E { Neg 0 } )
    : String t ( string_from `ab` )
    : ~ Cur c @ Cur { ( string_data t ) 0 }
    : ( @ ?i inout Cur ( Vec E ) ) g ( twice \ inout Cur k ( Vec E ) a → ?i {
        ? >= . k pos ( vec_len [E] a ) { ^ @ ?i { F } } {}
        : i v ( ev a . k pos )
        ( adv k )
        ^ @ ?i { T v }
    } )
    : ?i r ( g c ar )
    ( nurl_println_int ?? r { T v → v F → -1 } )
    ^ 0
}
