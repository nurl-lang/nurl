// closure_that_wraps_the_callers_handed_on_with_its_argument: a function wraps its caller's closure in one of its own and hands that on with an argument: the caller's closure grows what is viewed
// What a body hands a closure that it captured, that closure does to the place that the body is run on.
// map: §2.11 | A2 | rejected | - | AGORA-2270: a function wraps its caller's closure in one of its own and hands that on with an argument: the caller's closure grows what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ ap ( @ v ( Vec i ) ) f ( Vec i ) x → v { ( f x ) }

: Hd { ( @ v ( Vec i ) ) f i n }

@ run ( @ v ( Vec i ) ) a ( Vec i ) x → v { ( ap \ ( Vec i ) p → v { ( a p ) } x ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v ) ( run \ ( Vec i ) p → v { ( grow p ) } v )
    ^ ( first w )
}
