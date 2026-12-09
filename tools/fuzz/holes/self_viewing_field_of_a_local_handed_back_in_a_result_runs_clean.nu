// map: §2.10 | A2 | runs-clean | - | AGORA-869: a self-viewing struct field of a local handed back in a result literal
// A literal handed back moves the fields it names out of the local: the field's view of its own Vec's heap block is held of the literal's field from there.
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

@ meta_of i x → !Pair String {
    : Outer o @ Outer { ( mk x ) ( vec_new [i] ) }
    ^ @ !Pair String { T . o meta }
}

@ main → i { ?? ( meta_of 42 ) { T p → { ( nurl_println_int ( slice_at [i] . p s 0 ) ) } F _ → {} } ^ 0 }
