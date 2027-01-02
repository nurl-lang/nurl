// closure_changes_its_argument_and_runs_another_in_vec_each_refused: as closure_changes_its_argument_through_another, run by vec_each
// map: §2.11 | A2 | rejected | - | AGORA-2270: as closure_changes_its_argument_through_another, run by vec_each
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ ap ( @ v ( Vec i ) ) f ( Vec i ) x → v { ( f x ) }

@ look ( Slice i ) x → v { ( nurl_println_int ( first x ) ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ v ( Vec i ) ) gr \ ( Vec i ) p → v { ( grow p ) }
    : ( @ v ( Vec i ) ) rd \ ( Vec i ) p → v { ( look w ) }
    : ( @ v ) rd0 \ → v { ( look w ) }
    : ( @ v ) gr0 \ → v { ( grow v ) }
    : ( Vec ( Vec i ) ) vs ( vec_new [( Vec i )] ) ( vec_push [( Vec i )] vs v ) : ( Slice i ) w2 ( slice_from_vec [i] ( vec_at [( Vec i )] vs 0 ) ) : ( @ v ) r2 \ → v { ( look w2 ) } ( vec_each [( Vec i )] vs \ ( Vec i ) p → v { ( gr p ) ( r2 ) } )
    ^ 0
}
