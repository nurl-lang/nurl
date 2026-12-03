// arc_payload_changed_by_a_closure_through_a_captured_vec_six_structs_down: AGORA-1122 follow-up — a closure captures the Vec inside an Arc's payload six structs down a binding and pushes into it when it runs: an Arc's payload changed in place. The ownership engine applied the body's effects to the capture's place cut five steps deep, and left out the payload the cut dropped (the loan's deep tails); they are applied now.
// map: §6.5 | A3 | rejected | - | AGORA-1122 follow-up: an Arc payload changed by a closure through a Vec captured six structs down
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
    : ( Arc Page ) x ( arc_new [Page] @ Page { ( vec_zeroed [u] 8 ) } )
    : H6 h @ H6 { @ H5 { @ H4 { @ H3 { @ H2 { @ H1 { ( arc_clone [Page] x ) 1 } } } } } }
    : ( Vec u ) v . ( arc_get [Page] . . . . . . h a a a a a a ) data
    : ( @ v ) f \ → v { ( vec_push [u] v # u 1 ) }
    ( f )
    ^ 0
}
