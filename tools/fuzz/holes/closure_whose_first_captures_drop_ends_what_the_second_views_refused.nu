// closure_whose_first_captures_drop_ends_what_the_second_views_refused: a closure that ran releases its first capture, whose drop ends what the second one's drop reads
// As drop_value_in_a_closure_that_ran_reads_a_view_that_ended_refused, within one environment.
// map: §2.14 | A2 | rejected | - | AGORA-2247: a closure that ran releases its first capture, whose drop ends what the second one's drop reads
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mix sink Wr a sink Rd x → ( @ i ) { ^ \ → i { ^ + ( rc_strong [( Vec i )] . a r ) ( first . x vw ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : ( @ i ) g ( mix @ Wr { r } @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } )
    ^ ( g )
}
