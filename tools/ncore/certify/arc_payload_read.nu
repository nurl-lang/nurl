// (AGORA-1738) An `Arc`: made, cloned, its payload read in place (a number, a
// Vec's element, a String), one inside another's payload and one inside a
// Vec, each block released once with its last share.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

: App { ( Vec i ) seen String name i n }

: Pair { ( Arc App ) app i k }

@ app_new i n → ( Arc App ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    ^ ( arc_new [App] @ App { v ( string_from `a name long enough for the heap` ) n } )
}

@ first ( Arc App ) a → i { ^ ( vec_at [i] . ( arc_get [App] a ) seen 0 ) }

@ weight ( Arc App ) a → i {
    : App p ( arc_get [App] a )
    ^ + ( string_len . p name ) . p n
}

@ inner Pair p → i { ^ + . p k . ( arc_get [App] . p app ) n }

@ total ( Vec ( Arc App ) ) xs → i {
    : i n ( vec_len [( Arc App )] xs )
    : ~ i k 0
    : ~ i t 0
    ~ < k n {
        = t + t . ( arc_get [App] ( vec_at [( Arc App )] xs k ) ) n
        = k + k 1
    }
    ^ t
}

@ main → i {
    : ( Arc App ) a ( app_new 3 )
    : ( Vec ( Arc App ) ) xs ( vec_new [( Arc App )] )
    ( vec_push [( Arc App )] xs ( arc_clone [App] a ) )
    ( vec_push [( Arc App )] xs ( app_new 4 ) )
    : ( Arc Pair ) q ( arc_new [Pair] @ Pair { ( arc_clone [App] a ) 1 } )
    : i t + ( first a ) + ( weight a ) + ( inner ( arc_get [Pair] q ) ) ( total xs )
    ^ - t 48
}
