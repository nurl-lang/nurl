// arc_holder_viewing_a_local_made_by_a_call_pushed_into_a_vec_read_after_the_local: AGORA-869 — a call's result whose Arc payload holds a view of the caller's local String, pushed into a Vec that outlives the local, then read (what another thread may receive holds a view of this frame's storage)
// map: §6.5 | A2 | rejected | - | AGORA-869: a call's result whose Arc payload views a local, pushed into a Vec that outlives the local
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/thread.nu`

: Tk { ( Vec s ) idx }
: H { ( Arc Tk ) a }

@ make s key → H {
    : Tk t @ Tk { ( vec_new [s] ) }
    ( vec_push [s] . t idx key )
    ^ @ H { ( arc_new [Tk] t ) }
}

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    {
        : String loc ( string_from `a key that lives on the heap, long enough` )
        ( vec_push [H] v ( make ( string_data loc ) ) )
    }
    ( nurl_println ( vec_at [s] . ( arc_get [Tk] . ( vec_at [H] v 0 ) a ) idx 0 ) )
    ^ 0
}
