// index_panic_past_a_call_s_slice_whose_element_destructor_panics_is_the_first_panic_runs_clean: an element read and an element store past the end of a slice a call made, whose element's destructor panics, under `recover`; `recover` reports the index panic, and each element is dropped once.
// Guard for the review of github#2697 (AGORA-1189): the failing index check released the call's slice inline before it raised the index panic, so an element's destructor panicked first and `recover` reported that panic instead of the out-of-range index.
// map: §7.2 | A2 | runs-clean | - | review of github#2697 guard: an out-of-range index into a call's slice is the first panic; the slice is released by the unwind, each element once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: ~ i g_drops 0

: Bomb { String tag i boom }

% Drop Bomb {
    @ drop Bomb b → v {
        = g_drops + g_drops 1
        ? == . b boom 1 { ( panic `panic in drop` ) } {}
    }
}

@ bomb s tag i boom → Bomb { ^ @ Bomb { ( string_from tag ) boom } }

@ mk → [Bomb { ^ [Bomb | ( bomb `first` 0 ) ( bomb `second` 1 ) ( bomb `third` 0 )] }

@ read_past i k → v {
    : Bomb b . ( mk ) k
}

@ store_past i k → v { = . ( mk ) k ( bomb `stored` 0 ) }

@ check s what ! v PanicInfo r i want → v {
    ?? r {
        T _ → { ( nurl_eprintln ( nurl_str_cat `probe check failed: no panic in ` what ) ) }
        F e → {
            ? == 0 ( nurl_str_starts ( string_data . e msg ) `index out of bounds` ) { ( nurl_eprintln ( nurl_str_cat3 `probe check failed: ` what ` reported another panic first` ) ) } {}
        }
    }
    ? != g_drops want { ( nurl_eprintln ( nurl_str_cat `probe check failed: wrong drop count after ` what ) ) } {}
    ( nurl_println ( nurl_str_cat what ` done` ) )
}

@ main → i {
    : i k 5
    : !v PanicInfo a ( recover \ → v { ( read_past k ) } )
    ( check `read` a 3 )
    : !v PanicInfo b ( recover \ → v { ( store_past k ) } )
    ( check `store` b 6 )
    ^ 0
}
