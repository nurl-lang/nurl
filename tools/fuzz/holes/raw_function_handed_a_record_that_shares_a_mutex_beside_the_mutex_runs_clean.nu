// raw_function_handed_a_record_that_shares_a_mutex_beside_the_mutex_runs_clean: a closure hands a record to a function whose body uses raw memory; four fields down the record holds a share of a Mutex, and the function that runs the closure holds another.
// What a raw function does to its parameter is not taken for a change of what such a handle shares: two threads may use its shares at once, so nothing changes it under a borrow. A first form of AGORA-1559's fix took it so, and refused compiler/tests/log_record.nu.
// map: §2.10 | A2 | runs-clean | - | AGORA-1559: a raw function's change of a parameter is none of what a handle shares between threads
$ `stdlib/core/string.nu`
$ `stdlib/std/thread.nu`

: Cx { Mutex m i n }

: Two { Cx cx i n }

: Three { Two two i n }

: Rec { String text Three three }

@ show Rec r → v { ( nurl_println ( string_data . r text ) ) }

unsafe @ emit Rec r → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    ( string_push_str . r text ` in the log` )
    ( show r )
}

@ with Cx c ( @ v ) body → v {
    ( mutex_lock . c m )
    ( body )
    ( mutex_unlock . c m )
}

@ main → i {
    : Cx c @ Cx { ( mutex_new ) 1 }
    ( with c \ → v {
        : Rec r @ Rec { ( string_from `a line` ) @ Three { @ Two { c 1 } 1 } }
        ( emit r )
    } )
    ^ 0
}
