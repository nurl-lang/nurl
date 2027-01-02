// closure_that_was_made_goes_after_its_run_in_a_callee_refused: a callee runs what its caller's closure made, and lets go of it: the destructor of what that captured runs there
// map: §2.11 | A2 | rejected | - | AGORA-2270: a callee runs what its caller's closure made, and lets go of it: the destructor of what that captured runs there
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

@ run ( @ ( @ i ) i ) m → i { : ( @ i ) g ( m 3 ) ^ ( g ) }

@ main → i {
    : ( Rc ( Vec i ) ) q ( rc_new [( Vec i )] ( mk 3 ) )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] q ) )
    ( nurl_println_int ( run \ i n → ( @ i ) { ^ ( writer @ Wr { ( rc_clone [( Vec i )] q ) } ) } ) )
    ^ ( first w )
}
