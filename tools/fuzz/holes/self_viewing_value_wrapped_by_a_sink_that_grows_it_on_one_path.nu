// self_viewing_value_wrapped_by_a_sink_that_grows_it_on_one_path: a value whose slice field views its own Vec field, handed to a `sink` that grows the Vec on one path before handing the value back, then read through the result
// On the path that grows it the slice views the Vec's old buffer, which the push may move or free: the caller's read reads freed memory. A callee that changes the value on any path hands back no untouched whole, so the caller's views of its own parts end at the call (SM_RMOVES, AGORA-869).
// main 87f2efc: refused (a part of argument 1 views what the call changes in it).
// map: §2.10 | A2 | rejected | - | AGORA-869: a sink grows a self-viewing value's Vec on one path, the caller reads its slice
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

@ wrap sink H2 h b c → W {
    : W w @ W { h 1 }
    ? c { ^ w } {}
    : ~ i k 0
    ~ < k 100 { ( vec_push [i] . . w h v k ) = k + k 1 }
    ^ w
}

@ main → i {
    : W w ( wrap ( mk ) F )
    ^ - ( slice_at [i] . . w h s 0 ) 5
}
