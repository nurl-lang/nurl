// drop_value_in_a_closure_in_a_field_released_before_what_it_views_runs_clean: the release of a struct releases the closure in its field, whose capture's drop reads a view of what goes after it
// The order that the refused ones have the other way round: the struct is declared last.
// map: §2.14 | A2 | runs-clean | - | AGORA-2254: the release of a struct releases the closure in its field, whose capture's drop reads a view of what goes after it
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
    : Wr a @ Wr { r }
    : Hold h @ Hold { ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) 1 }
    : ?( @ i ) o @ ?( @ i ) { T ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) }
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    ( vec_push [( @ i )] fs ( reader @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) } ) )
    ( nurl_println_int + . h n ( vec_len [( @ i )] fs ) )
    ^ 0
}
