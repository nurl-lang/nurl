// closure_parameter_in_a_returned_closure_reads_what_it_captured_after_it_ended_refused: a function hands back a closure over its closure parameter, whose own capture ends before the result runs
// A closure handed back as it is has a copy of the environment, which copies nothing in: the twin of closure_parameter_in_a_closure_of_a_returned_struct_outlives_what_it_captured_runs_clean without an owner on the way.
// map: §7.5 | A2 | rejected | - | AGORA-2254: a returned closure over a closure parameter holds the handles that the parameter's closure held, no copies
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

@ one i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ wrap ( @ i ) send → ( @ i ) { ^ \ → i { ^ ( send ) } }

@ main → i {
    : ~ ( @ i ) m ( wrap \ → i { ^ 0 } )
    {
        : ( Rc ( Vec i ) ) un ( rc_new [( Vec i )] ( one 7 ) )
        = m ( wrap \ → i { ^ ( vec_len [i] ( rc_get [( Vec i )] un ) ) } )
    }
    ^ ( m )
}
