// arc_payload_changed_in_place_six_structs_down: AGORA-1122 — `arc_get` of an Arc six structs down a binding lends its payload, and a push into the payload's Vec changes it in place: a data race once the Arc is shared. The ownership engine follows a loan's place five steps deep; the cut dropped the payload's `*`, so the change read as one to the struct around the Arc. A cut loan now keeps the payloads below its cut.
// map: §6.5 | A3 | rejected | - | AGORA-1122: an Arc payload six structs down changed in place through what arc_get lends
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

: Page { ( Vec u ) data }
: H1 { ( Arc Page ) a i tag }
: H2 { H1 a }
: H3 { H2 a }
: H4 { H3 a }
: H5 { H4 a }
: H6 { H5 a }

@ main → i {
    : ( Arc Page ) a ( arc_new [Page] @ Page { ( vec_zeroed [u] 64 ) } )
    : H6 h @ H6 { @ H5 { @ H4 { @ H3 { @ H2 { @ H1 { ( arc_clone [Page] a ) 1 } } } } } }
    ( vec_push [u] . ( arc_get [Page] . . . . . . h a a a a a a ) data # u 7 )
    ^ 0
}
