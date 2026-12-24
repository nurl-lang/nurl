// parameter_with_a_destructor_only_read_by_a_closure_runs_clean: a parameter the closure only reads stays the caller's (beside AGORA-1575).
// map: §2.14 | A2 | runs-clean | - | …one the closure only reads
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Sh { ( Rc ( Vec String ) ) r }

% Drop Sh { @ drop Sh d → v { ( vec_clear [String] ( rc_get [( Vec String )] . d r ) ) } }

@ peek Sh a → i { ^ 1 }

@ f Sh z → i { : ( @ i ) g \ → i { ^ ( peek z ) } ^ ( g ) }

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `a string long enough for the heap` ) )
    : ( Rc ( Vec String ) ) r ( rc_new [( Vec String )] v )
    : Sh z @ Sh { ( rc_clone [( Vec String )] r ) }
    : String e ( vec_at [String] ( rc_get [( Vec String )] r ) 0 )
    ( nurl_println_int ( f z ) )
    ( nurl_println ( string_data e ) )
    ^ 0
}
