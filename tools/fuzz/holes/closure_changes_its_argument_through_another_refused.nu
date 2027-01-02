// closure_changes_its_argument_through_another_refused: a closure given the argument has it changed by one closure that it captured, and a view of it read by another
// map: §2.11 | A2 | rejected | - | AGORA-2270: a closure given the argument has it changed by one closure that it captured, and a view of it read by another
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
    ( ap \ ( Vec i ) p → v { ( gr p ) ( rd0 ) } v )
    ^ 0
}
