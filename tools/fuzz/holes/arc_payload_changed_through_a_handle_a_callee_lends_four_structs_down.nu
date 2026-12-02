// arc_payload_changed_through_a_handle_a_callee_lends_four_structs_down: AGORA-1122 — a callee hands back the Arc handle four structs down its parameter, and the caller pushes into the payload it reaches through it: an Arc's payload changed in place. A summary keeps a lend three steps deep; the caller typed the rest of the path, `*.data`, from the struct the cut stops at, found no payload there, and the change read as none. The summary now keeps the type at the lend's real place (an anchor), and the caller types the rest from it.
// map: §6.5 | A3 | rejected | - | AGORA-1122: an Arc payload changed through a handle a callee lends from four structs down its parameter
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

: Page { ( Vec u ) data }
: H1 { ( Arc Page ) a i tag }
: H2 { H1 a }
: H3 { H2 a }
: H4 { H3 a }

@ inner H4 h → ( Arc Page ) { ^ . . . . h a a a a }

@ main → i {
    : ( Arc Page ) x ( arc_new [Page] @ Page { ( vec_zeroed [u] 8 ) } )
    : H4 h @ H4 { @ H3 { @ H2 { @ H1 { ( arc_clone [Page] x ) 1 } } } }
    ( vec_push [u] . ( arc_get [Page] ( inner h ) ) data # u 1 )
    ^ 0
}
