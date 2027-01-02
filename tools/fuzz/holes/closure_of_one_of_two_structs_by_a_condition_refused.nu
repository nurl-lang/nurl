// closure_of_one_of_two_structs_by_a_condition_refused: a closure in one of two structs that a condition chooses grows what is viewed
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure in one of two structs that a condition chooses grows what is viewed
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

: H { ( @ v ( Vec i ) ) f i n }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : H m @ H { \ ( Vec i ) p → v { ( grow p ) } 1 }
    : ( Slice i ) w ( slice_from_vec [i] v )
    : H z ? > ( first w ) 0 m @ H { \ ( Vec i ) p → v {} 1 }
    : ( @ v ( Vec i ) ) g . z f ( g v )
    ^ ( first w )
}
