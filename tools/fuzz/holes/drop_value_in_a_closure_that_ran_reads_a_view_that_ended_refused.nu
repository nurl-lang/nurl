// drop_value_in_a_closure_that_ran_reads_a_view_that_ended_refused: the drop of a value a closure holds reads its view after what it views went
// The closure ran once, and the checker took its captures for given away by the run, and their views with them.
// map: §2.14 | A2 | rejected | - | AGORA-2254: the drop of a value a closure holds reads its view after what it views went
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( @ i ) g ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } )
    : Wr a @ Wr { r }
    ^ ( g )
}
