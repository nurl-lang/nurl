// locked_set_of_a_struct_with_a_closure_refused: a closure put into a Locked with a struct around it is not known: the one that locked_new was given is taken for it
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure put into a Locked with a struct around it is not known: the one that locked_new was given is taken for it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/thread.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

: H { ( @ v ( Vec i ) ) f i n }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Locked H ) h ( locked_new [H] @ H { \ ( Vec i ) p → v {} 1 } )
    ( locked_set [H] h @ H { \ ( Vec i ) p → v { ( grow p ) } 1 } )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : H z ( locked_get [H] h ) : ( @ v ( Vec i ) ) g . z f ( g v )
    ^ ( first w )
}
