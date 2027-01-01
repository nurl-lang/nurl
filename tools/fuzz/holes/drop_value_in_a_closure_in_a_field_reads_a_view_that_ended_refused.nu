// drop_value_in_a_closure_in_a_field_reads_a_view_that_ended_refused: the release of a struct releases the closure in its field, and the drop of what that one captured reads a view that ended
// The type of a closure says nothing of what it captured, and so the release of the struct ran no destructor.
// map: §2.14 | A2 | rejected | - | AGORA-2254: the release of a struct releases the closure in its field, and the drop of what that one captured reads a view that ended
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

: Hold { ( @ i ) f i n }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : Hold h @ Hold { ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) 1 }
    : Wr a @ Wr { r }
    ^ . h n
}
