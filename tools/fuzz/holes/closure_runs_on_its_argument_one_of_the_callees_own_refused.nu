// closure_runs_on_its_argument_one_of_the_callees_own_refused: …on another argument of it
// map: §2.11 | A2 | rejected | - | AGORA-2270: …on another argument of it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

@ run ( @ v ( @ v ( Vec i ) ) ( Vec i ) ) d ( Vec i ) x → v { ( d \ ( Vec i ) p → v { ( grow p ) } x ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    ( run \ ( @ v ( Vec i ) ) b ( Vec i ) q → v { ( b q ) } v )
    ^ ( first w )
}
