// struct_with_a_closure_folded_refused: vec_fold gives the struct with a closure that the program's closure made, and the first value is taken for it
// map: §2.11 | A2 | rejected | - | AGORA-2270: vec_fold gives the struct with a closure that the program's closure made, and the first value is taken for it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

: Hc { ( @ v ( Vec i ) ) f i n }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Vec i ) c ( mk 1 ) : Hc d ( vec_fold [i Hc] c @ Hc { \ ( Vec i ) p → v {} 1 } \ Hc a i x → Hc { ^ @ Hc { \ ( Vec i ) p → v { ( grow p ) } 1 } } )
    : ( Slice i ) w ( slice_from_vec [i] v )
    { : Hc z9 d : ( @ v ( Vec i ) ) g . z9 f ( g v ) }
    ( nurl_println_int ( first w ) )
    ^ 0
}
