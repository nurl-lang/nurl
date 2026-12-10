// A data enum holding a Vec in one variant and a string in another: each payload lent where its arm matched.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | Item {
    Nums ( Vec i )
    Name String
    Blank
}

@ size Item t → i {
    ^ ?? t {
        Nums v → ( vec_len [i] v )
        Name s → ( string_len s )
        Blank → 0
    }
}

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 4 )
    ( vec_push [i] v 5 )
    : Item a @ Item { Nums v }
    : Item b @ Item { Name ( string_from `abc` ) }
    : Item c @ Item { Blank }
    ^ - + + ( size a ) ( size b ) ( size c ) 5
}
