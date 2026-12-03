// closure_grows_a_vec_captured_six_structs_down_an_rc_runs_clean: AGORA-1122 follow-up control — a closure grows a Vec captured from an Rc's payload six structs down, and the payload is read through another handle after it: an Rc's payload may change in place, and nothing reads the old buffer.
// map: §2.10, §7.6 | A2 | runs-clean | - | AGORA-1122 follow-up control: a closure grows a Vec captured six structs down an Rc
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
    : ( Rc Page ) r ( rc_new [Page] @ Page { ( vec_zeroed [u] 8 ) } )
    : R6 h @ R6 { @ R5 { @ R4 { @ R3 { @ R2 { @ R1 { ( rc_clone [Page] r ) 1 } } } } } }
    : ( Vec u ) v . ( rc_get [Page] . . . . . . h a a a a a a ) data
    : ( @ v ) f \ → v { ( vec_push [u] v # u 1 ) }
    ( f )
    ^ - # i ( vec_len [u] . ( rc_get [Page] r ) data ) 9
}
