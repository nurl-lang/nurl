// rc_payload_view_six_structs_down_read_before_a_push_runs_clean: AGORA-1122 control — a view of the bytes in an Rc's payload six structs down, and one a callee lends twelve structs down, are read before a push through another handle of the same Rc moves the buffer: nothing reads the old buffer. A loan that keeps the payloads below its cut ends at the push, not before.
// map: §2.10, §7.6 | A2 | runs-clean | - | AGORA-1122 control: views into an Rc payload six and twelve structs down, used before a push through another handle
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
: H7 { H6 a }
: H8 { H7 a }
: H9 { H8 a }
: H10 { H9 a }
: H11 { H10 a }
: H12 { H11 a }

@ holder_bytes H12 h → ( Slice u ) {
    ^ ( slice_from_vec [u] . ( rc_get [Page] . . . . . . . . . . . . h a a a a a a a a a a a a ) data )
}

@ main → i {
    : ( Rc Page ) r ( rc_new [Page] @ Page { ( vec_zeroed [u] 4 ) } )
    : H6 h @ H6 { @ H5 { @ H4 { @ H3 { @ H2 { @ H1 { ( rc_clone [Page] r ) 1 } } } } } }
    : H12 g @ H12 { @ H11 { @ H10 { @ H9 { @ H8 { @ H7 { @ H6 { @ H5 { @ H4 { @ H3 { @ H2 { @ H1 { ( rc_clone [Page] r ) 2 } } } } } } } } } } } }
    : ( Slice u ) s ( slice_from_vec [u] . ( rc_get [Page] . . . . . . h a a a a a a ) data )
    : ( Slice u ) t ( holder_bytes g )
    : i x + # i ( slice_at [u] s 1 ) # i ( slice_at [u] t 2 )
    ( vec_push [u] . ( rc_get [Page] r ) data # u 1 )
    ^ x
}
