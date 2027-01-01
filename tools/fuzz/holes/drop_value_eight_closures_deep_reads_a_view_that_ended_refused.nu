// drop_value_eight_closures_deep_reads_a_view_that_ended_refused: the release of a closure eight closures deep: the drop of what the innermost one captured reads a view that ended
// The release followed closures six steps in.
// map: §2.14 | A2 | rejected | - | AGORA-2254: the release of a closure eight closures deep: the drop of what the innermost one captured reads a view that ended
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ keep i n sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ + n ( b ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( @ i ) g ( keep 1 ( keep 2 ( keep 3 ( keep 4 ( keep 5 ( keep 6 ( keep 7 ( keep 8 ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) ) ) ) ) ) ) ) )
    : Wr a @ Wr { r }
    ^ 0
}
