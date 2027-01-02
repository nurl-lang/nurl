// closure_hands_back_the_view_in_a_field_into_another_struct_refused: …and hands it back in another struct
// map: §2.11 | A2 | rejected | - | AGORA-2270: …and hands it back in another struct
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: B { ( Slice i ) s i n }

@ ap ( @ ( Slice i ) ( Slice i ) ) f B o → B { ^ @ B { ( f . o s ) 1 } }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : B d ( ap \ ( Slice i ) p → ( Slice i ) { ^ p } @ B { ( slice_from_vec [i] v ) 1 } )
    = v ( mk 8 )
    ^ ( first . d s )
}
