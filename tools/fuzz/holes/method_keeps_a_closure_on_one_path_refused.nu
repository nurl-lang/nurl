// method_keeps_a_closure_on_one_path_refused: a method of a trait object keeps the closure that it takes over on one path, and lets go of it on the other
// map: §2.11 | A2 | rejected | - | AGORA-2270: a method of a trait object keeps the closure that it takes over on one path, and lets go of it on the other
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

% Act [T] { @ act T h ( Vec ( @ i ) ) fs sink ( @ i ) x b c → v }

: Hh { i n }

% Act Hh { @ act Hh h ( Vec ( @ i ) ) fs sink ( @ i ) x b c → v { ? c { ( vec_push [( @ i )] fs x ) } {} } }

@ main → i {
    : ( Rc ( Vec i ) ) q ( rc_new [( Vec i )] ( mk 3 ) )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] q ) )
    : %Act d ( dyn Act @ Hh { 1 } )
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    ( act d fs ( writer @ Wr { ( rc_clone [( Vec i )] q ) } ) F )
    ^ ( first w )
}
