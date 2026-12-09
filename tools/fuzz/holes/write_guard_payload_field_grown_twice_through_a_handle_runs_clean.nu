// write_guard_payload_field_grown_twice_through_a_handle_runs_clean: a Vec field of a write guard's value (the lock in a struct an Arc shares), bound by name and grown twice through that binding, then read through it
// Guard: `wguard_get` and the guard are the library's. The ownership engine reading raw bodies (--engine-rawwalk) told the library's functions from the program's by opening the file name the core IR gives them (`stdlib/…`), a path only from the library's root: from a package's root `wguard_get`'s raw body read as the program's, its result as a handle of a place inside the guard's `ctl` block (a part the engine's types do not have), and every handle of it ended at the first push (AGORA-869). The engine now knows the library by that name. compiler/tests/lib_root.sh compiles this file from a package's root.
// main c37ef6a with --engine-rawwalk, compiled from outside the checkout: refused ("'buf' borrows from field 'val' of an element of 'g.ctl', which ended at line …"); from the checkout's root and in the default mode: accepted, clean.
// map: §2.10 | A1 | runs-clean | - | AGORA-869: a write guard's Vec field grown twice through a handle of it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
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
        : i start . b start
        : ( Vec u ) buf . b buf
        ( vec_push_word_u8 buf 1 4 F )
        ( vec_push_word_u8 buf 2 4 F )
        ^ + start ( vec_len [u] buf )
    }
    ( nurl_println ( nurl_str_int n ) )
    ^ 0
}
