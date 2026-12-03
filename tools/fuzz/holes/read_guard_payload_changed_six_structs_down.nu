// read_guard_payload_changed_six_structs_down: AGORA-1122 — a read guard of an RwLocked, kept six structs down a binding, lends its payload, and a push into the payload's Vec changes it in place: every reader holding a guard reads it at once, a data race. The ownership engine follows a loan's place five steps deep; the cut dropped the guard's `*`, so the change read as one to the struct around the guard. A cut loan now keeps what a `% Frozen` handle lends below its cut.
// map: §6.5 | A3 | rejected | - | AGORA-1122: a read guard's payload six structs down changed in place
$ `stdlib/core/vec.nu`
$ `stdlib/std/rwlock.nu`

: Page { ( Vec u ) data }
: H1 { ( RGuard Page ) g i tag }
: H2 { H1 a }
: H3 { H2 a }
: H4 { H3 a }
: H5 { H4 a }
: H6 { H5 a }

@ main → i {
    : ( RwLocked Page ) l ( rw_new [Page] @ Page { ( vec_zeroed [u] 16 ) } )
    : H6 h @ H6 { @ H5 { @ H4 { @ H3 { @ H2 { @ H1 { ( rw_read [Page] l ) 1 } } } } } }
    ( vec_push [u] . ( rguard_get [Page] . . . . . . h a a a a a g ) data 9 )
    ^ 0
}
