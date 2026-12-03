// rc_payload_view_read_after_a_closure_grows_a_captured_vec_six_structs_down: AGORA-1122 follow-up — a view of the bytes in an Rc's payload is read after a closure, run once, grows the same payload's Vec through a capture reached six structs down another handle: a use after free (ASan, with --engine-only). The closure's body's effects reached only the capture's cut place; the payload below it, which ends the view, is reached now.
// map: §2.10, §7.6 | A2 | rejected | - | AGORA-1122 follow-up: an Rc payload view read after a closure grows the payload's Vec through a capture six structs down
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/rc.nu`

: Page { ( Vec u ) data }
: H1 { ( Arc Page ) a i tag }
: R1 { ( Rc Page ) a i tag }
: H2 { H1 a }
: R2 { R1 a }
: H3 { H2 a }
: R3 { R2 a }
: H4 { H3 a }
: R4 { R3 a }
: H5 { H4 a }
: R5 { R4 a }
: H6 { H5 a }
: R6 { R5 a }

@ main → i {
    : ( Rc Page ) r ( rc_new [Page] @ Page { ( vec_zeroed [u] 4 ) } )
    : R6 h @ R6 { @ R5 { @ R4 { @ R3 { @ R2 { @ R1 { ( rc_clone [Page] r ) 1 } } } } } }
    : ( Slice u ) s ( slice_from_vec [u] . ( rc_get [Page] r ) data )
    : ( Vec u ) v . ( rc_get [Page] . . . . . . h a a a a a a ) data
    : ( @ v ) f \ → v { : ~ i k 0 ~ < k 1000 { ( vec_push [u] v # u 1 ) = k + k 1 } }
    ( f )
    ^ # i ( slice_at [u] s 2 )
}
