// self_viewing_value_handed_to_a_sink_that_wraps_it_or_drops_it_at_exit_runs_clean: a value whose slice field views its own Vec field, handed to a `sink` that either wraps it whole in its result or lets it go at its exit untouched, then read through the result
// On the run that wraps it, the result holds the value whole, untouched, and its slice still views its own Vec; on the other, the value is released whole at the callee's exit and nothing of it is in the result. The views it held of its own parts go with it into the result (SM_RMOVES, AGORA-869).
// main 87f2efc: refused (a part of argument 1 views what the call changes in it).
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a self-viewing value wrapped by a sink or released at its exit, read through the result
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H2 { ( Slice i ) s ( Vec i ) v }
: W { H2 h i k }

@ mk → H2 {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    ^ @ H2 { s a }
}

@ wrap sink H2 h b c → ?W {
    ? c { ^ @ ?W { F } } {}
    ^ @ ?W { T @ W { h 1 } }
}

@ main → i {
    ?? ( wrap ( mk ) F ) {
        T w → { ^ - ( slice_at [i] . . w h s 0 ) 5 }
        F → { ^ 1 }
    }
}
