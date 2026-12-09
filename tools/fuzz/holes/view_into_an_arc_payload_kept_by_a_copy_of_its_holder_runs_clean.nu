// view_into_an_arc_payload_kept_by_a_copy_of_its_holder_runs_clean: AGORA-869 — a struct holding an Arc whose payload views its own Vec, copied into a literal out of a match-payload local that ends before the copy is read: the copy shares the payload, so the views in it are the copy's
// map: §6.5 | A2 | runs-clean | - | AGORA-869: a view into an Arc payload, kept by a copy of its holder after the holder ended
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`

: Tk { ( Vec String ) arena ( Vec s ) idx }
: H { ( Arc Tk ) a }
: Set { H h }
: M { Set st }

@ put ( Vec String ) arena ( Vec s ) idx String key → v {
    ( vec_push [String] arena key )
    : String e ( vec_at [String] arena - ( vec_len [String] arena ) 1 )
    ( vec_push [s] idx ( string_data e ) )
}

@ fill Tk t → v {
    ( put . t arena . t idx ( string_from `the first key, long enough for the heap` ) )
}

@ make → H {
    : Tk t @ Tk { ( vec_new [String] ) ( vec_new [s] ) }
    ( fill t )
    ^ @ H { ( arc_new [Tk] t ) }
}

@ mk → !M String {
    ^ @ !M String { T @ M { @ Set { ( make ) } } }
}

@ main → i {
    : ~ ? Set keep @ ?Set { F }
    ?? ( mk ) {
        T m → { = keep @ ?Set { T . m st } }
        F e → { ^ 1 }
    }
    ?? keep {
        T s → { ( nurl_println ( vec_at [s] . ( arc_get [Tk] . . s h a ) idx 0 ) ) }
        F → {}
    }
    ^ 0
}
