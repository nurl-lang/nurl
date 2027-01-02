// closure_in_a_heap_that_goes: a Heap of closures goes: the `% Drop` of a capture replaces what is viewed
// A struct around its elements has no `*`: a closure put there is somewhere in it.
// map: §2.11 | A2 | rejected | - | AGORA-2270: a Heap of closures goes: the `% Drop` of a capture replaces what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/heap.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    { : ( Heap ( @ i ) ) h ( heap_new [( @ i )] ) ( heap_push [( @ i )] h ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) \ ( @ i ) a ( @ i ) b → i { ^ 0 } ) }
    ^ ( first w )
}
