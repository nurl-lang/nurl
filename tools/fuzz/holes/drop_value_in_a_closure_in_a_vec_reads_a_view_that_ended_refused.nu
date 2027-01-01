// drop_value_in_a_closure_in_a_vec_reads_a_view_that_ended_refused: the release of a Vec releases the closures in it, and the drop of what one captured reads a view that ended
// As drop_value_in_a_closure_in_a_field_reads_a_view_that_ended_refused, for an element.
// map: §2.14 | A2 | rejected | - | AGORA-2254: the release of a Vec releases the closures in it, and the drop of what one captured reads a view that ended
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
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    ( vec_push [( @ i )] fs ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) )
    : Wr a @ Wr { r }
    ^ ( vec_len [( @ i )] fs )
}
