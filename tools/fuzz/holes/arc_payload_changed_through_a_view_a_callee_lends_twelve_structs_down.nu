// arc_payload_changed_through_a_view_a_callee_lends_twelve_structs_down: AGORA-1122 — a callee hands back a view of the bytes inside the payload of an Arc twelve structs down its parameter, and the caller writes through it: an Arc's payload changed in place, a data race once the Arc is shared. The ownership engine kept the summary's lend three steps deep, and a caller's loan that stops above the Arc said nothing of its payload; the summary now keeps the payloads below its cut (SM_DEEP).
// map: §6.5 | A3 | rejected | - | AGORA-1122: an Arc payload changed through a view a callee lends from twelve structs down its parameter
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: Page { ( Vec u ) data }
: H1 { ( Arc Page ) a i tag }
: H2 { H1 a }
: H3 { H2 a }
: H4 { H3 a }
: H5 { H4 a }
: H6 { H5 a }
: H7 { H6 a }
: H8 { H7 a }
: H9 { H8 a }
: H10 { H9 a }
: H11 { H10 a }
: H12 { H11 a }

@ holder_bytes H12 h → ( Slice u ) {
    ^ ( slice_from_vec [u] . ( arc_get [Page] . . . . . . . . . . . . h a a a a a a a a a a a a ) data )
}

@ main → i {
    : ( Arc Page ) a ( arc_new [Page] @ Page { ( vec_zeroed [u] 64 ) } )
    : H12 h @ H12 { @ H11 { @ H10 { @ H9 { @ H8 { @ H7 { @ H6 { @ H5 { @ H4 { @ H3 { @ H2 { @ H1 { ( arc_clone [Page] a ) 1 } } } } } } } } } } } }
    : ( Slice u ) s ( holder_bytes h )
    ( slice_put [u] s 3 # u 7 )
    ^ 0
}
