// sink_view_put_into_a_vec_refused: a `sink` parameter that is a view is put into a container of another argument
// map: §2.11 | A2 | rejected | - | AGORA-2270: a `sink` parameter that is a view is put into a container of another argument
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: B { ( Vec ( Slice i ) ) parts }

@ add sink B b sink ( Slice i ) x → B { ( vec_push [( Slice i )] . b parts x ) ^ b }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : B b ( add @ B { ( vec_new [( Slice i )] ) } ( slice_from_vec [i] v ) )
    = v ( mk 9 )
    ^ ( first ( vec_at [( Slice i )] . b parts 0 ) )
}
