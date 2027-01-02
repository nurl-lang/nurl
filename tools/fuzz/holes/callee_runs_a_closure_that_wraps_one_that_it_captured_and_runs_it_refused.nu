// callee_runs_a_closure_that_wraps_one_that_it_captured_and_runs_it_refused: a callee runs a closure that runs what one of its captures makes of another
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee runs a closure that runs what one of its captures makes of another
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ grow ( Vec i ) p → v { : ~ i k 0 ~ < k 1000 { ( vec_push [i] p k ) = k + k 1 } }

@ look ( Vec i ) p → v { ( nurl_println_int ( vec_len [i] p ) ) }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( mk 3 ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ go ( @ v ) f → v { ( f ) }

@ main → i {
    : ( Vec i ) v ( mk 7 )
    : ( Slice i ) w ( slice_from_vec [i] v )
    : ( @ ( @ v ( Vec i ) ) ( @ v ( Vec i ) ) ) d \ ( @ v ( Vec i ) ) a → ( @ v ( Vec i ) ) { ^ a }
    : ( @ v ( Vec i ) ) a \ ( Vec i ) p → v { ( grow p ) }
    ( go \ → v { : ( @ v ( Vec i ) ) g ( d a ) ( g v ) } )
    ^ ( first w )
}
