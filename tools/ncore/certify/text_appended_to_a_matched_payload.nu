// AGORA-2167: text appended in place to what a match lends, or to a name for a
// field, is a change through that name: it is read on after it, as it is after a
// `vec_push`.
$ `stdlib/core/string.nu`

: Config { String name i n }

@ grown → i {
    : ~ i n 0
    : ?String o @ ?String { T ( string_from `a` ) }
    ?? o {
        T r → {
            ( string_push_str r `bc` )
            ( string_push_char r 65 )
            = n ( string_len r )
        }
        F _ → {}
    }
    ^ n
}

@ renamed Config c → i {
    : String n . c name
    ( string_push_str n `bc` )
    ( string_push_char n 65 )
    ^ + ( string_len n ) ( string_len . c name )
}

@ main → i {
    : Config c @ Config { ( string_from `m` ) 1 }
    ^ - + ( grown ) ( renamed c ) 12
}
