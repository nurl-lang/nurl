// AGORA-2244: a Vec of options, or of results, in the term: pushed to, read
// through a borrow and through a copy, and dropped with what it holds.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Item { String name i n }

@ count ( Vec ? String ) v → i { ^ ( vec_len [? String] v ) }

@ fill i n → ( Vec ? String ) {
    : ( Vec ? String ) v ( vec_new [? String] )
    : ~ i k 0
    ~ < k n {
        ? == % k 2 0 { ( vec_push [? String] v @ ?String { T ( string_from `even` ) } ) } { ( vec_push [? String] v @ ?String { F } ) }
        = k + k 1
    }
    ^ v
}

@ items i n → ( Vec ? Item ) {
    : ( Vec ? Item ) v ( vec_new [? Item] )
    ( vec_push [? Item] v @ ?Item { T @ Item { ( string_from `one` ) n } } )
    ( vec_push [? Item] v @ ?Item { F } )
    ^ v
}

@ numbers i n → i {
    : ( Vec ? i ) v ( vec_new [? i] )
    ( vec_push [? i] v @ ?i { T n } )
    ( vec_push [? i] v @ ?i { F } )
    ^ ( vec_len [? i] v )
}

@ outcomes i n → ( Vec ! i String ) {
    : ( Vec ! i String ) v ( vec_new [! i String] )
    ( vec_push [! i String] v @ !i String { T n } )
    ( vec_push [! i String] v @ !i String { F ( string_from `no` ) } )
    ^ v
}

@ main → i {
    : ( Vec ? String ) a ( fill 5 )
    : ( Vec ? Item ) b ( items 2 )
    : ( Vec ! i String ) c ( outcomes 3 )
    : i n + + + ( count a ) ( vec_len [? Item] b ) ( vec_len [! i String] c ) ( numbers 4 )
    ( nurl_print `counted\n` )
    ^ ? == n 11 0 1
}
