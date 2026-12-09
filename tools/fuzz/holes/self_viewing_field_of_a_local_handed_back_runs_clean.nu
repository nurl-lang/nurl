// map: §2.10 | A2 | runs-clean | - | AGORA-869: a self-viewing struct field of a local handed back by `^ . o meta`
// The return moves the field out whole; its view of its own Vec's heap block leaves with it, and the caller's result holds it (selfholds), as for a whole binding handed back.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

: Pair { ( Slice i ) s ( Vec i ) v }
: Outer { Pair meta ( Vec i ) shards }

@ mk i x → Pair {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a x )
    : ~ Pair h @ Pair { ( slice_empty [i] ) a }
    = . h s ( slice_from_vec [i] . h v )
    ^ h
}

@ open i x → !Outer String {
    ? > x 100 { ^ @ !Outer String { F ( string_from `big` ) } } {}
    ^ @ !Outer String { T @ Outer { ( mk x ) ( vec_new [i] ) } }
}

@ meta_of i x → Pair {
    : Pair m0 ( mk x )
    : Outer o @ Outer { m0 ( vec_new [i] ) }
    ^ . o meta
}

@ main → i { : Pair p ( meta_of 42 ) ( nurl_println_int ( slice_at [i] . p s 0 ) ) ^ 0 }
