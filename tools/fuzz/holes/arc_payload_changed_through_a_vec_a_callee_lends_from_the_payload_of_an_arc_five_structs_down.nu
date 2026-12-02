// arc_payload_changed_through_a_vec_a_callee_lends_from_the_payload_of_an_arc_five_structs_down: AGORA-1122 — a callee hands back the Vec three steps inside the payload of the Arc it is given, and the caller hands it the Arc five structs down a binding and pushes into the Vec: an Arc's payload changed in place. The caller's loan, past five steps, is cut above the payload's `*`; the summary's lend, past three, keeps an anchor, which must not stop the caller from finding the payload below its own cut.
// map: §6.5 | A3 | rejected | - | AGORA-1122: an Arc payload changed through a Vec a callee lends from inside the payload of an Arc five structs down
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

: R { ( Vec u ) buf }
: Q { R b }
: P { Q a }
: H1 { ( Arc P ) a i tag }
: H2 { H1 a }
: H3 { H2 a }
: H4 { H3 a }
: H5 { H4 a }

@ bufof ( Arc P ) p → ( Vec u ) { ^ . . . ( arc_get [P] p ) a b buf }

@ main → i {
    : ( Arc P ) x ( arc_new [P] @ P { @ Q { @ R { ( vec_zeroed [u] 8 ) } } } )
    : H5 h @ H5 { @ H4 { @ H3 { @ H2 { @ H1 { ( arc_clone [P] x ) 1 } } } } }
    ( vec_push [u] ( bufof . . . . . h a a a a a ) # u 1 )
    ^ 0
}
