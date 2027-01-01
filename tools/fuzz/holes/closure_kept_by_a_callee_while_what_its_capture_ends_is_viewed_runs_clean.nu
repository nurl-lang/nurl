// closure_kept_by_a_callee_while_what_its_capture_ends_is_viewed_runs_clean: closures whose capture's drop empties an Rc's Vec are pushed, stored and handed on while a view of it is in use, and go after it
// A callee that keeps the closure releases nothing of it. What is released is seen where it goes.
// map: §2.14 | A2 | runs-clean | - | AGORA-2254: closures whose capture's drop empties an Rc's Vec are pushed, stored and handed on while a view of it is in use, and go after it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Hold { ( @ i ) f i n }

@ keep sink ( @ i ) b i n → Hold { ^ @ Hold { b n } }

@ wrap sink ( @ i ) b → ( @ i ) { ^ \ → i { ^ ( b ) } }

@ fill inout Hold h sink ( @ i ) b → v { = h @ Hold { b 2 } }

@ add ( Vec ( @ i ) ) fs sink ( @ i ) b → v { ( vec_push [( @ i )] fs b ) }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    : ~ Hold h ( keep \ → i { ^ 0 } 1 )
    {
        : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
        ( vec_push [( @ i )] fs ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) )
        ( add fs ( wrap ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) ) )
        ( fill h ( wrap ( writer @ Wr { ( rc_clone [( Vec i )] r ) } ) ) )
        ( nurl_println_int + ( first w ) . h n )
    }
    ( vec_free [( @ i )] fs )
    ( nurl_println_int ( vec_len [i] ( rc_get [( Vec i )] r ) ) )
    ^ 0
}
