// parameter_with_a_destructor_captured_by_a_closure_that_never_runs: the function takes `z` over for its closure and, the closure not run, releases it at its exit: the destructor cleared the shared Vec the caller still viewed, and the summary said nothing of it (AGORA-1575).
// Closed: such a parameter's release is in the summary, as a `sink` parameter's is (FX_FRAME_DROPS).
// map: §2.14 | A2 | rejected | - | a parameter taken over for a closure that does not run
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Sh { ( Rc ( Vec String ) ) r }

% Drop Sh { @ drop Sh d → v { ( vec_clear [String] ( rc_get [( Vec String )] . d r ) ) } }

@ eat sink Sh a → i { ^ 1 }

@ f Sh z → i { : ( @ i ) g \ → i { ^ ( eat z ) } ^ 0 }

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
