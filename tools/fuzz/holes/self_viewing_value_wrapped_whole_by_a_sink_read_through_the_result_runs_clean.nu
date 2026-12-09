// self_viewing_value_wrapped_whole_by_a_sink_read_through_the_result_runs_clean: a value whose slice field views its own Vec field, handed to a `sink` that hands it back whole as a field of its result, then read through the result
// The callee changes nothing of the value and hands it back whole, in field h of its result: the slice still views the Vec beside it. The views it held of its own parts are views of the result's there (SM_RMOVES, AGORA-869).
// main 87f2efc, the default build: refused (a part of argument 1 views what the call changes in it).
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a self-viewing value wrapped whole by a sink, read through the result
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

@ wrap sink H2 h → W { ^ @ W { h 1 } }

@ main → i {
    : W w ( wrap ( mk ) )
    ^ - ( slice_at [i] . . w h s 0 ) 5
}
