// self_viewing_literal_handed_through_a_sink_read_runs_clean: a literal whose slice field views its own Vec field, handed to a `sink` that hands it back whole, then read
// The value the callee hands back is the literal itself: its slice still views its own Vec, which nothing changed. The views a consumed argument held of its own parts go with it into the result (AGORA-869).
// main 87f2efc, the default build: accepted; --walk-decides: refused.
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a self-viewing literal handed through a sink that hands it back, read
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
    ^ - ( slice_at [i] . w s 0 ) 5
}
