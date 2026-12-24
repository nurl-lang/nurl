// closure_copied_from_a_vec_back_into_it_in_a_loop_runs_clean: `( vec_push v ( vec_at v k ) )` in a loop, the closures in `v` copies of one that gives away an Rc it took over
// Guard: a copy of a kept copy was given a share with a name of its own, another in every round, and the check did not end.
// map: §7.5 | A1 | runs-clean | - | AGORA-1524: a copy of a kept closure has the share the kept one has
// check: default-build (a stop at run time is an exit of 134)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ eat sink ( Rc String ) a → i { ^ ( string_len ( rc_get [String] a ) ) }

@ main → i {
    : ( Rc String ) z ( rc_new [String] ( mk 1 ) )
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : ( Vec ( @ i ) ) v ( vec_new [( @ i )] )
    ( vec_push [( @ i )] v g )
    : ~ i k 0
    ~ < k 5 {
        : ( @ i ) h ( vec_at [( @ i )] v k )
        ( vec_push [( @ i )] v h )
        ( nurl_println_int ( h ) )
        = k + k 1
    }
    ^ 0
}
