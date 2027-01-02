// closure_that_is_an_element_of_a_parameter_captured_refused: …out of a parameter's element
// map: §7.5 | A2 | rejected | - | AGORA-2270: …out of a parameter's element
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

@ u ( @ ( @ i ) i ) p → v {}

@ f ( Vec ( @ i ) ) e → v { : ( @ i ) a ( vec_at [( @ i )] e 0 ) ( u \ i k → ( @ i ) { ^ a } ) }

@ main → i {
    : ( Rc ( Vec i ) ) q ( rc_new [( Vec i )] ( mk 3 ) )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] q ) )
    : ( Vec ( @ i ) ) e ( vec_new [( @ i )] )
    ( vec_push [( @ i )] e ( writer @ Wr { ( rc_clone [( Vec i )] q ) } ) )
    ( f e )
    ^ ( first w )
}
