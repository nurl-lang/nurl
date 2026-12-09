// map: §2.10 | A2 | rejected | - | AGORA-869: a self-viewing struct field whose Vec grew after the view was made, handed back by `^ . o meta`
// The growth ended the view; the return of the field does not bring it back.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

: Pair { ( Slice i ) s ( Vec i ) v }
: Outer { Pair meta ( Vec i ) shards }

@ meta_of i x → Pair {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a x )
    : ~ Outer o @ Outer { @ Pair { ( slice_empty [i] ) a } ( vec_new [i] ) }
    = . . o meta s ( slice_from_vec [i] . . o meta v )
    ( vec_push [i] . . o meta v 7 ) ( vec_push [i] . . o meta v 7 ) ( vec_push [i] . . o meta v 7 ) ( vec_push [i] . . o meta v 7 )
    ^ . o meta
}

@ main → i { : Pair p ( meta_of 42 ) ( nurl_println_int ( slice_at [i] . p s 0 ) ) ^ 0 }
