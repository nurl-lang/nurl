// binding_given_a_new_value_after_a_closure_took_the_old_that_never_runs: the closure never runs: its environment releases the old value, the binding the new one
// map: §7.5 | A1 | runs-clean | - | AGORA-1524: a run takes the environment's value
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ eatv sink ( Vec String ) a → i { ^ ( vec_len [String] a ) }

@ run ( @ i ) f → i { ^ ( f ) }

@ keep b c ( @ i ) f → i { ^ ? c ( f ) 0 }

@ main → i {
    : ~ String z ( mk 1 )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    = z ( mk 22 )
    ( nurl_println_int ( keep F g ) )
    ( nurl_println_int ( string_len z ) )
    ^ 0
}
