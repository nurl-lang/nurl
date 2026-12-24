// second_name_of_a_parameter_with_a_destructor_captured_by_a_closure_that_never_runs: the same where the closure gives a second name of the parameter away, `: Sh y z` (AGORA-1575).
// map: §2.14 | A2 | rejected | - | …by a second name of it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/panic.nu`

: Sh { ( Rc ( Vec String ) ) r }

% Drop Sh { @ drop Sh d → v { ( vec_clear [String] ( rc_get [( Vec String )] . d r ) ) } }

@ eat sink Sh a → i { ^ 1 }

@ peek Sh a → i { ^ 2 }

@ run ( @ i ) g → i { ^ ( g ) }

@ f Sh z → i { : Sh y z : ( @ i ) g \ → i { ^ ( eat y ) } ^ 0 }

@ main → i { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( string_from `a string long enough for the heap` ) )
    : ( Rc ( Vec String ) ) r ( rc_new [( Vec String )] v ) : Sh z @ Sh { ( rc_clone [( Vec String )] r ) }
    : String e ( vec_at [String] ( rc_get [( Vec String )] r ) 0 ) ( nurl_println_int ( f z ) ) ( nurl_println ( string_data e ) ) ^ 0 }
