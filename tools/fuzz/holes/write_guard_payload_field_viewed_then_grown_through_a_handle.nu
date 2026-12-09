// write_guard_payload_field_viewed_then_grown_through_a_handle: a view of a write guard's Vec field kept past a push through a handle of that field
// The push may move the field's buffer: the view points into the old one. The library's functions known as the library's wherever the compile runs (AGORA-869), the view of the payload's field still ends when the field is grown through another name of it.
// map: §2.10 | A1 | rejected | - | AGORA-869: a view of a write guard's Vec field used after a push through a handle of it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rwlock.nu`
$ `stdlib/std/arc.nu`

: Log { ( Vec u ) buf i start }
: Wal { ( RwLocked Log ) pend i base }

@ main → i {
    : ( Arc Wal ) a ( arc_new [Wal] @ Wal { ( rw_new [Log] @ Log { ( vec_new [u] ) 7 } ) 0 } )
    : Wal x ( arc_get [Wal] a )
    : i n {
        : ( WGuard Log ) g ( rw_write [Log] . x pend )
        : Log b ( wguard_get [Log] g )
        : ( Vec u ) buf . b buf
        ( vec_push [u] buf # u 1 )
        : ( Slice u ) s ( slice_from_vec [u] buf )
        ( vec_push [u] buf # u 2 )
        ^ # i ( slice_at [u] s 0 )
    }
    ( nurl_println ( nurl_str_int n ) )
    ^ 0
}
