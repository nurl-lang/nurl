// self_viewing_value_wrapped_whole_by_a_sink_grown_through_the_result_then_read: a value whose slice field views its own Vec field, wrapped whole by a `sink`; the caller grows the Vec through the result, then reads the slice
// The slice views the Vec's old buffer, which growing it may move or free: the read reads freed memory. The views the value held of its own parts go into the result with it, and end where the result's Vec is changed (SM_RMOVES, AGORA-869).
// main 87f2efc: refused (at the call).
// map: §2.10 | A2 | rejected | - | AGORA-869: a self-viewing value wrapped by a sink, its Vec grown through the result, its slice read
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
    : ~ i k 0
    ~ < k 100 { ( vec_push [i] . . w h v k ) = k + k 1 }
    ^ - ( slice_at [i] . . w h s 0 ) 5
}
