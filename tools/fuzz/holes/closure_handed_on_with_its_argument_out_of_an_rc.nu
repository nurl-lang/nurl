// closure_handed_on_with_its_argument_out_of_an_rc: a function reads a closure out of an Rc and hands it to another that runs it on an argument: the closure grows what is viewed
// A copy of the caller's closure is the caller's: what it is run on is said to the caller (`cloargs`).
// map: §2.11 | A2 | rejected | - | AGORA-2270: a function reads a closure out of an Rc and hands it to another that runs it on an argument: the closure grows what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ ap ( @ v ( Vec i ) ) f ( Vec i ) x → v { ( f x ) }

@ run ( Rc ( @ v ( Vec i ) ) ) f ( Vec i ) x → v { ( ap ( rc_get [( @ v ( Vec i ) )] f ) x ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( @ v ( Vec i ) ) ) f ( rc_new [( @ v ( Vec i ) )] \ ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } } )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run f v )
    ^ ( first w )
}
