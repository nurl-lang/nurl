// closure_runs_on_its_capture_what_a_maker_around_another_made_refused: …on what a maker of the callee's own makes of the caller's
// map: §2.11 | A2 | rejected | - | AGORA-2270: …on what a maker of the callee's own makes of the caller's
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

@ run ( @ v ( @ ( @ v ( Vec i ) ) i ) ) d ( @ v ( Vec i ) ) a → v { ( d \ i n → ( @ v ( Vec i ) ) { ^ a } ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ ( @ ( @ v ( Vec i ) ) i ) b → v { : ( @ v ( Vec i ) ) g ( b 1 ) ( g v ) } \ ( Vec i ) p → v { ( grow p ) } )
    ^ ( first w )
}
