// self_viewing_literal_handed_through_a_sink_and_grown_after: a literal whose slice field views its own Vec field, handed to a `sink` that hands it back, then grown and read
// The callee hands its argument back whole, so the slice still views the Vec inside the result: growing that Vec moves its buffer, and the slice reads freed memory. The ownership engine moved the literal into the call and then looked for what it held in the moved binding, which held nothing any more: the result came back viewing nothing, and the read after the push was let through (AGORA-869). What a consumed argument held is now taken from what the call was handed, and its views of its own parts are views of the result's parts.
// main 87f2efc, the default build: accepted, and the read is a use after free (valgrind); --walk-decides: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a self-viewing literal handed through a sink that hands it back, grown, then read
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H2 { ( Slice i ) s ( Vec i ) v }

@ idh sink H2 h → H2 { ^ h }

@ mk → H2 {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : H2 g ( idh @ H2 { s a } )
    ^ g
}

@ main → i {
    : H2 w ( mk )
    : ~ i k 0
    ~ < k 100 { ( vec_push [i] . w v k ) = k + k 1 }
    ^ - ( slice_at [i] . w s 0 ) 5
}
