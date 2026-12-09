// map: §2.10 | A2 | rejected | - | AGORA-869: a self-viewing struct field whose Vec grew after the view was made, handed back in a result literal
// The growth ended the view (the buffer moved). Moving the field out must not bring it back: refused at the hand-over, where the field still holds the ended view.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

: Pair { ( Slice i ) s ( Vec i ) v }
: Outer { Pair meta ( Vec i ) shards }

@ meta_of i x → !Pair String {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a x )
    : ~ Outer o @ Outer { @ Pair { ( slice_empty [i] ) a } ( vec_new [i] ) }
    = . . o meta s ( slice_from_vec [i] . . o meta v )
    ( vec_push [i] . . o meta v 7 ) ( vec_push [i] . . o meta v 7 ) ( vec_push [i] . . o meta v 7 ) ( vec_push [i] . . o meta v 7 )
    ^ @ !Pair String { T . o meta }
}

@ main → i { ?? ( meta_of 42 ) { T p → { ( nurl_println_int ( slice_at [i] . p s 0 ) ) } F _ → {} } ^ 0 }
