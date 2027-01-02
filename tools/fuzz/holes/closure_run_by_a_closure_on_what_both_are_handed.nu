// closure_run_by_a_closure_on_what_both_are_handed: a function runs a closure on another and on a value: the first runs the second on that value, which grows what is viewed
// What a body hands a closure among its own arguments, that one does to the place given here.
// map: §2.11 | A2 | rejected | - | AGORA-2270: a function runs a closure on another and on a value: the first runs the second on that value, which grows what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ ap ( @ v ( Vec i ) ) f ( Vec i ) x → v { ( f x ) }

: Hd { ( @ v ( Vec i ) ) f i n }

@ ap2 ( @ v ( @ v ( Vec i ) ) ( Vec i ) ) f ( @ v ( Vec i ) ) a ( Vec i ) x → v { ( f a x ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( @ v ( Vec i ) ) g \ ( Vec i ) p → v { ( grow p ) }
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( ap2 \ ( @ v ( Vec i ) ) a ( Vec i ) x → v { ( a x ) } g v )
    ^ ( first w )
}
