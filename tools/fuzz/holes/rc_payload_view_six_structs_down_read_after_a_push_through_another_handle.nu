// rc_payload_view_six_structs_down_read_after_a_push_through_another_handle: AGORA-1122 — a view of the bytes in an Rc's payload, reached six structs down a binding, is read after a push through another handle of the same Rc moved the buffer: a use after free. The ownership engine follows a loan's place five steps deep; the cut dropped the payload's `*`, so the push into a payload of that type did not end the view. A cut loan now keeps the payloads below its cut.
// map: §2.10, §7.6 | A2 | rejected | - | AGORA-1122: a view into an Rc payload six structs down read after a push through another handle
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Page { ( Vec u ) data }
: H1 { ( Rc Page ) a i tag }
: H2 { H1 a }
: H3 { H2 a }
: H4 { H3 a }
: H5 { H4 a }
: H6 { H5 a }

@ main → i {
    : ( Rc Page ) r ( rc_new [Page] @ Page { ( vec_zeroed [u] 4 ) } )
    : H6 h @ H6 { @ H5 { @ H4 { @ H3 { @ H2 { @ H1 { ( rc_clone [Page] r ) 1 } } } } } }
    : ( Slice u ) s ( slice_from_vec [u] . ( rc_get [Page] . . . . . . h a a a a a a ) data )
    : ~ i k 0
    ~ < k 1000 { ( vec_push [u] . ( rc_get [Page] r ) data # u 1 ) = k + k 1 }
    ^ # i ( slice_at [u] s 2 )
}
