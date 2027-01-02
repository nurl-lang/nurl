// made_closure_of_an_argument_pushed_by_a_closure_into_another_runs_clean: a closure pushes what one argument made onto another
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: a closure pushes what one argument made onto another
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println ( nurl_str_int ( vec_len [i] p ) ) ) }

@ last ( Vec ( @ v ( Vec i ) ) ) q ( Vec i ) v → v { ?? ( vec_get [( @ v ( Vec i ) )] q - ( vec_len [( @ v ( Vec i ) )] q ) 1 ) { T g → { ( g v ) } F → {} } }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( Vec ( @ v ( Vec i ) ) ) q ( vec_new [( @ v ( Vec i ) )] )
    : ( @ v ( Vec ( @ v ( Vec i ) ) ) ( @ ( @ v ( Vec i ) ) i ) ) put \ ( Vec ( @ v ( Vec i ) ) ) x ( @ ( @ v ( Vec i ) ) i ) m → v { ( vec_push [( @ v ( Vec i ) )] x ( m 3 ) ) }
    ( put q \ i n → ( @ v ( Vec i ) ) { ^ \ ( Vec i ) p → v { ( look p ) } } )
    ( last q v )
    ^ ( first w )
}
