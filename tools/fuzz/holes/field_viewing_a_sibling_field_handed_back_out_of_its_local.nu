// map: §2.10 | A2 | rejected | - | AGORA-869: a struct field whose slice views a sibling field of the local, handed back
// Only the field moves out; the sibling it views is released with the local on the way out. Still refused beside a field that views its own heap blocks, which takes them with it.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

: Pair { ( Slice i ) s ( Vec i ) v }
: Outer { Pair meta ( Vec i ) shards }

@ meta_of i x → !Pair String {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a x )
    : ~ Outer o @ Outer { @ Pair { ( slice_empty [i] ) ( vec_new [i] ) } a }
    = . . o meta s ( slice_from_vec [i] . o shards )
    ^ @ !Pair String { T . o meta }
}

@ main → i { ?? ( meta_of 42 ) { T p → { ( nurl_println_int ( slice_at [i] . p s 0 ) ) } F _ → {} } ^ 0 }
