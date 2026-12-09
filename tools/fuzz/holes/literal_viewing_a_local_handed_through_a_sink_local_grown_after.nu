// literal_viewing_a_local_handed_through_a_sink_local_grown_after: a literal holding a view of a local Vec, handed to a `sink` that hands it back, the local grown and the view read
// The result is the literal, and its slice views the local's buffer, which the push moves. The ownership engine looked for what the literal held in the binding the call had moved it out of, found nothing, and the result came back holding no view (AGORA-869).
// main 87f2efc, the default build: accepted, and the read is a use after free (valgrind); --walk-decides: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a literal viewing a local, handed through a sink, the local grown, the view read
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H2 { ( Slice i ) s ( Vec i ) v }

@ idh sink H2 h → H2 { ^ h }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : H2 g ( idh @ H2 { ( slice_from_vec [i] a ) ( vec_new [i] ) } )
    : ~ i k 0
    ~ < k 100 { ( vec_push [i] a k ) = k + k 1 }
    ^ - ( slice_at [i] . g s 0 ) 5
}
