// slice_element_destructor_panics_under_recover_runs_clean: an owned slice whose middle element's destructor panics under `recover`, released at its binding's scope end and as the temporary a store into a call's slice wrote into; the elements before it are dropped once and the ones after it still are.
// Guard for the review of github#2697 (AGORA-1189): the slice's drop glue walked the elements in a plain loop while the buffer's journal registration still named all of them, so the panic's drain dropped the slice again from its first element.
// main 907f5b562: accepted, heap-use-after-free in drop__Bomb under __slice_drop__Bomb in nurl__jrnl_drain (the first element dropped twice); the elements after the panicking one were never dropped.
// map: §7.2 | A2 | runs-clean | - | review of github#2697 guard: a slice element's destructor that panics is passed before it runs, the elements before it are dropped once, the ones after it still are, and the buffer is freed
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: Bomb { String tag i boom }

% Drop Bomb {
    @ drop Bomb b → v {
        ( nurl_println ( nurl_str_cat `drop ` ( string_data . b tag ) ) )
        ? == . b boom 1 { ( panic ( nurl_str_cat `panic in drop ` ( string_data . b tag ) ) ) } {}
    }
}

@ bomb s tag i boom → Bomb { ^ @ Bomb { ( string_from tag ) boom } }

@ mk s pre → [Bomb {
    ^ [Bomb | ( bomb ( nurl_str_cat pre ` first` ) 0 ) ( bomb ( nurl_str_cat pre ` second` ) 1 ) ( bomb ( nurl_str_cat pre ` third` ) 0 )]
}

@ named → v {
    : [Bomb xs ( mk `named` )
    ( nurl_println `named made` )
}

@ store i k → v { = . ( mk `store` ) k ( bomb `stored` 0 ) }

@ report ! v PanicInfo r → v {
    ?? r {
        T _ → { ( nurl_println `no panic` ) }
        F e → { ( nurl_println ( nurl_str_cat `recovered: ` ( string_data . e msg ) ) ) }
    }
}

@ main → i {
    : !v PanicInfo a ( recover \ → v { ( named ) } )
    ( report a )
    : i k 0
    : !v PanicInfo b ( recover \ → v { ( store k ) } )
    ( report b )
    ^ 0
}
