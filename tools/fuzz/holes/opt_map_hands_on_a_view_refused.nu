// opt_map_hands_on_a_view_refused: opt_map gives on the view that the option held
// map: §2.11 | A2 | rejected | - | AGORA-2270: opt_map gives on the view that the option held
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/option.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ?( Slice i ) o @ ?( Slice i ) { T ( slice_from_vec [i] v ) }
    : ?( Slice i ) q ( opt_map [( Slice i ) ( Slice i )] o \ ( Slice i ) p → ( Slice i ) { ^ p } )
    = v ( mk 8 )
    ^ ?? q { T x → ( first x ) F → 0 }
}
