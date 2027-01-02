// view_out_of_a_field_handed_to_a_closure_runs_clean: a view bound to a name first is refused, the field handed on at once is taken
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a view bound to a name first is refused, the field handed on at once is taken
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: V { ( Slice i ) s i n }

@ om V o ( @ ( Slice i ) ( Slice i ) ) f → ( Slice i ) { : ( Slice i ) x . o s ^ ( f x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : V o @ V { ( slice_from_vec [i] v ) 1 }
    : ( Slice i ) q ( om o \ ( Slice i ) p → ( Slice i ) { ^ p } )
    ^ ( first q )
}
