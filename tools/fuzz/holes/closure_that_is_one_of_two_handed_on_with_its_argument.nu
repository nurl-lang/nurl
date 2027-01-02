// closure_that_is_one_of_two_handed_on_with_its_argument: a function hands on one of two closures, its own or its caller's, with an argument: the caller's grows what is viewed
// A body that is known there does not say that the caller's is not run.
// map: §2.11 | A2 | rejected | - | AGORA-2270: a function hands on one of two closures, its own or its caller's, with an argument: the caller's grows what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ ap ( @ v ( Vec i ) ) f ( Vec i ) x → v { ( f x ) }

: Hd { ( @ v ( Vec i ) ) f i n }

@ run ( @ v ( Vec i ) ) a b c ( Vec i ) x → v { : ( @ v ( Vec i ) ) g ? c a \ ( Vec i ) p → v {} ( ap g x ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Slice i ) w ( slice_from_vec [i] v ) ( run \ ( Vec i ) p → v { ( grow p ) } T v )
    ^ ( first w )
}
