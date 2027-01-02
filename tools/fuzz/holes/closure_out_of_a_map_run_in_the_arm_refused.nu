// closure_out_of_a_map_run_in_the_arm_refused: a closure in a struct out of a HashMap grows what is viewed, in the arm
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure in a struct out of a HashMap grows what is viewed, in the arm
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

: H { ( @ v ( Vec i ) ) f i n }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( HashMap i H ) m ( map_new [i H] )
    { : ?H q ( map_set [i H] m 1 @ H { \ ( Vec i ) p → v { ( grow p ) } 1 } \ i k → i { ^ k } \ i a i b → b { ^ == a b } ) }
    : ( Slice i ) w ( slice_from_vec [i] v )
    ?? ( map_get [i H] m 1 \ i k → i { ^ k } \ i a i b → b { ^ == a b } ) { T z → { : ( @ v ( Vec i ) ) g . z f ( g v ) } F → {} }
    ^ ( first w )
}
