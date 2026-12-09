// self_viewing_value_handed_to_a_sink_that_releases_it_then_reads_a_view_copied_out: a value whose slice field views its own Vec field, handed to a `sink` that copies the slice out, releases the value, then reads the slice
// The slice the callee copied out views the value's own Vec, which the release freed: reading it reads freed memory. The callee cannot tell that view from one of the caller's own storage; the caller must refuse to hand a value that views its own parts to a callee that releases it before its exit (SM_RMOVES, AGORA-869).
// main 87f2efc: refused (a part of argument 1 views what the call changes in it).
// map: §2.10 | A2 | rejected | - | AGORA-869: a sink releases a self-viewing value, then reads a view it copied out of it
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

@ drop_h sink H2 h → i { ^ 0 }

@ wrap sink H2 h b c → ?W {
    ? c {
        : ( Slice i ) s . h s
        ( drop_h h )
        ? == ( slice_at [i] s 0 ) 5 { ^ @ ?W { F } } {}
        ^ @ ?W { F }
    } {}
    ^ @ ?W { T @ W { h 1 } }
}

@ main → i {
    ?? ( wrap ( mk ) T ) {
        T w → { ^ - ( slice_at [i] . . w h s 0 ) 5 }
        F → { ^ 0 }
    }
}
