// hash_closure_of_map_set_changes_refused: map_set does not say that it runs the closures it is given
// map: §2.11 | A2 | rejected | - | AGORA-2270: map_set does not say that it runs the closures it is given
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( HashMap i i ) m ( map_new [i i] ) { : ?i q ( map_set [i i] m 1 2 \ i k → i { ( grow v ) ^ ( hash_int k ) } \ i a i b → b { ^ == a b } ) } { : ?i q ( map_set [i i] m 1 2 \ i k → i { ( grow v ) ^ ( hash_int k ) } \ i a i b → b { ^ == a b } ) }
    ( nurl_println_int ( first w ) )
    ^ 0
}
