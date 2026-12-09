// self_viewing_arc_holder_made_by_a_call_pushed_into_a_vec_runs_clean: AGORA-869 — a call's result whose Arc payload views its own fields, pushed straight into a Vec: it moves whole, its views of its own blocks go with it (no other thread can be handed a view of this frame's storage)
// map: §6.5 | A2 | runs-clean | - | AGORA-869: a call's result whose Arc payload views its own fields, pushed into a Vec
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

: Tk { ( Vec String ) arena ( Vec s ) idx }
: H { ( Arc Tk ) a }

@ put ( Vec String ) arena ( Vec s ) idx String key → v {
    ( vec_push [String] arena key )
    : String e ( vec_at [String] arena - ( vec_len [String] arena ) 1 )
    ( vec_push [s] idx ( string_data e ) )
}

@ make → H {
    : Tk t @ Tk { ( vec_new [String] ) ( vec_new [s] ) }
    ( put . t arena . t idx ( string_from `the first key, long enough for the heap` ) )
    ^ @ H { ( arc_new [Tk] t ) }
}

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( make ) )
    ( nurl_println ( vec_at [s] . ( arc_get [Tk] . ( vec_at [H] v 0 ) a ) idx 0 ) )
    ^ 0
}
