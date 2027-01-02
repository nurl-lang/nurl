// closure_out_of_a_field_boxed_for_a_call_refused: a trait object made for a call has a copy of a closure out of a field, and goes after it
// map: §7.5 | A2 | rejected | - | AGORA-2270: a trait object made for a call has a copy of a closure out of a field, and goes after it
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

% Act [T] { @ act T h → v }

: Hh { ( @ i ) f i n }

% Act Hh { @ act Hh h → v {} }

@ u %Act p → v {}

@ main → i {
    : ( Rc ( Vec i ) ) q ( rc_new [( Vec i )] ( mk 3 ) )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] q ) )
    : Hh h @ Hh { ( writer @ Wr { ( rc_clone [( Vec i )] q ) } ) 1 }
    ( u ( dyn Act @ Hh { . h f 1 } ) )
    ^ ( first w )
}
