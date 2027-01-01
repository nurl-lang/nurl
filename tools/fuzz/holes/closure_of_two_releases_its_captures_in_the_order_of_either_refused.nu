// closure_of_two_releases_its_captures_in_the_order_of_either_refused: a closure that may be one of two: the second's first capture ends what its second views, which the first holds too
// What a release reads depends on what the one before it did: each order that one of the two has is gone through.
// map: §2.14 | A2 | rejected | - | AGORA-2247: a closure that may be one of two: the second's first capture ends what its second views, which the first holds too
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ one i n sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + n ( b ) } }

@ two sink ( @ i ) a sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + ( a ) ( b ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : b c > ( nurl_argc ) 9
    : ( @ i ) g ? c
    ( one 1 ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) )
    ( two ( writer @ Wr { r } ) ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) )
    ( nurl_println_int ( g ) )
    ^ 0
}
