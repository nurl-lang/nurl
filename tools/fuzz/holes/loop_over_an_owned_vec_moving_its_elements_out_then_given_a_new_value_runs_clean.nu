// loop_over_an_owned_vec_moving_its_elements_out_then_given_a_new_value_runs_clean: AGORA-1073 guard — a loop over a Vec this function owns hands every element to a sink; the Vec is then given a new value and used again: accepted
// map: §2.5 | A2 | runs-clean | - | AGORA-1073 guard: an owned Vec drained by its loop, given a new value, used again
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

@ eat sink ( Rc i ) r → v {}

@ main → i {
    : ~ ( Vec ( Rc i ) ) t ( vec_new [( Rc i )] )
    ( vec_push [( Rc i )] t ( rc_new [i] 5 ) )
    ( vec_push [( Rc i )] t ( rc_new [i] 6 ) )
    ~ x t { ( eat x ) }
    = t ( vec_new [( Rc i )] )
    ( vec_push [( Rc i )] t ( rc_new [i] 7 ) )
    : ~ i n 0
    ~ y t { = n + n ( rc_get [i] y ) }
    ( nurl_println_int n )
    ^ 0
}
