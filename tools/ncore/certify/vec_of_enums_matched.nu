// AGORA-2244: an element of a Vec is taken apart by a match where it lies:
// bound to a name first, or not.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Node { Leaf i Name String Many ( Vec i ) }

@ weight ( Vec Node ) v i k → i {
    ^ ?? ( vec_at [Node] v k ) { Leaf n → n Name s → ( string_len s ) Many w → ( vec_len [i] w ) }
}

@ weight_named ( Vec Node ) v i k → i {
    : Node e ( vec_at [Node] v k )
    ^ ?? e { Leaf n → n Name s → ( string_len s ) Many w → ( vec_len [i] w ) }
}

@ main → i {
    : ( Vec Node ) v ( vec_new [Node] )
    ( vec_push [Node] v @ Node { Leaf 5 } )
    ( vec_push [Node] v @ Node { Name ( string_from `abc` ) } )
    : ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w 1 )
    ( vec_push [Node] v @ Node { Many w } )
    : i n + + ( weight v 0 ) ( weight v 1 ) ( weight_named v 2 )
    ^ ? == n 9 0 1
}
