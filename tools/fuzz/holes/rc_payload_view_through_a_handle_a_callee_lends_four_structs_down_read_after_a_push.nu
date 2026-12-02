// rc_payload_view_through_a_handle_a_callee_lends_four_structs_down_read_after_a_push: AGORA-1122 — a callee hands back the Rc handle four structs down its parameter, the caller views the bytes in its payload, and reads them after a push through another handle of the same Rc moved the buffer: a use after free (ASan, with --engine-only). A summary keeps a lend three steps deep; the caller typed the rest of the path from the struct the cut stops at, found no payload, and the push did not end the view. The summary now keeps the type at the lend's real place (an anchor).
// map: §2.10, §7.6 | A2 | rejected | - | AGORA-1122: a view into an Rc payload through a handle a callee lends four structs down, read after a push through another handle
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Page { ( Vec u ) data }
: H1 { ( Rc Page ) a i tag }
: H2 { H1 a }
: H3 { H2 a }
: H4 { H3 a }

@ inner H4 h → ( Rc Page ) { ^ . . . . h a a a a }

@ main → i {
    : ( Rc Page ) r ( rc_new [Page] @ Page { ( vec_zeroed [u] 4 ) } )
    : H4 h @ H4 { @ H3 { @ H2 { @ H1 { ( rc_clone [Page] r ) 1 } } } }
    : ( Slice u ) s ( slice_from_vec [u] . ( rc_get [Page] ( inner h ) ) data )
    : ~ i k 0
    ~ < k 1000 { ( vec_push [u] . ( rc_get [Page] r ) data # u 1 ) = k + k 1 }
    ^ # i ( slice_at [u] s 2 )
}
