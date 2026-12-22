// view_of_a_foreach_body_local_kept_by_a_break: AGORA-1440: the same out of a `~ x v { … }` loop, from an arm of a `??`
// The arm's `break` leaves the arm and the body that bound the Vec.
// map: §2.5 | A2 | rejected | - | AGORA-1440: a view of a foreach body's local kept by a `break` in an arm
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ made i n → ( Vec i ) { : ~ ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ show ( Slice i ) v → v { ( nurl_println ( nurl_str_int ( slice_at [i] v 0 ) ) ) }

@ odd i n → ?i { ? == 1 % n 2 { ^ @ ?i { T n } } {} ^ @ ?i { F } }

@ main → i {
    : ( Vec i ) g ( made 1 )
    : ( Vec i ) xs ( made 3 )
    : ~ ( Slice i ) v ( slice_from_vec [i] g )
    ~ x xs {
        : ( Vec i ) b ( made x )
        = v ( slice_from_vec [i] b )
        ?? ( odd x ) { T k → { break } F → {} }
        = v ( slice_from_vec [i] g )
    }
    ( show v )
    ^ 0
}
