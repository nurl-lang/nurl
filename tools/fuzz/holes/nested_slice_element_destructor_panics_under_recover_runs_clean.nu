// nested_slice_element_destructor_panics_under_recover_runs_clean: a struct holding a slice, and a slice of such structs, whose inner element's destructor panics under `recover`; an element stored into slot 0 of a named slice before a later panic; and an element stored over one whose destructor panics. Every element is dropped once and every buffer freed.
// Guard for the review of github#2697 (AGORA-1189): a struct whose only droppable part is a slice field of elements with a destructor was taken for one whose drop runs no code, so the outer slice's glue walked it in a plain loop while its journal registration still named every struct, and the drain dropped the first again; and the store's drop of the replaced element released slot 0 through the whole slice's release, which turned the slice's journal registration into a bare block, so the later panic freed the buffer and leaked its elements; and the replaced element was dropped in its slot, still named by the registration, so a panic in its destructor ran that destructor again and left the new element to no one.
// main 907f5b562: accepted, heap-use-after-free in drop__Bomb under nurl__jrnl_drain (`held`, `held_many`); `store_over` ran `old b`'s destructor twice and leaked `new b`.
// map: §7.2 | A2 | runs-clean | - | review of github#2697 guard: an element's destructor that panics inside a nested slice is passed before it runs, nothing is dropped twice, every buffer is freed, a one-slot store leaves the slice's journal registration whole, and the element a store replaces is dropped once, after the store
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: ~ i g_drops 0

: Bomb { String tag i boom }

% Drop Bomb {
    @ drop Bomb b → v {
        = g_drops + g_drops 1
        ( nurl_println ( nurl_str_cat `drop ` ( string_data . b tag ) ) )
        ? == . b boom 1 { ( panic ( nurl_str_cat `panic in drop ` ( string_data . b tag ) ) ) } {}
    }
}

: Holder { [Bomb xs i n }

@ bomb s tag i boom → Bomb { ^ @ Bomb { ( string_from tag ) boom } }

@ row s pre i boom → [Bomb {
    ^ [Bomb | ( bomb ( nurl_str_cat pre ` a` ) 0 ) ( bomb ( nurl_str_cat pre ` b` ) boom ) ( bomb ( nurl_str_cat pre ` c` ) 0 )]
}

@ held_many → v {
    : [Holder hs [Holder | @ Holder { ( row `one` 0 ) 3 } @ Holder { ( row `two` 1 ) 3 } @ Holder { ( row `three` 0 ) 3 }]
    ( nurl_println `held_many made` )
}

@ held → v {
    : Holder h @ Holder { ( row `held` 1 ) 3 }
    ( nurl_println `held made` )
}

@ store_first → v {
    : [Bomb xs ( row `kept` 0 )
    = . xs 0 ( bomb `stored` 0 )
    ( panic `after the store` )
}

@ store_over → v {
    : [Bomb xs [Bomb | ( bomb `old a` 0 ) ( bomb `old b` 1 ) ( bomb `old c` 0 )]
    = . xs 1 ( bomb `new b` 0 )
    ( nurl_println `not reached` )
}

// The panic `recover` caught must be `want`, and the drops so far `drops`:
// a swallowed panic, another one, or an element dropped twice or not at
// all fails the probe.
@ report ! v PanicInfo r s want i drops → v {
    ?? r {
        T _ → { ( nurl_eprintln ( nurl_str_cat `probe check failed: no panic, expected ` want ) ) }
        F e → {
            ( nurl_println ( nurl_str_cat `recovered: ` ( string_data . e msg ) ) )
            ? == 0 ( nurl_str_eq ( string_data . e msg ) want ) { ( nurl_eprintln ( nurl_str_cat `probe check failed: another panic than ` want ) ) } {}
        }
    }
    ? != g_drops drops { ( nurl_eprintln ( nurl_str_cat `probe check failed: wrong drop count after ` want ) ) } {}
}

@ main → i {
    : !v PanicInfo a ( recover \ → v { ( held_many ) } )
    ( report a `panic in drop two b` 9 )
    : !v PanicInfo b ( recover \ → v { ( held ) } )
    ( report b `panic in drop held b` 12 )
    : !v PanicInfo c ( recover \ → v { ( store_first ) } )
    ( report c `after the store` 16 )
    : !v PanicInfo d ( recover \ → v { ( store_over ) } )
    ( report d `panic in drop old b` 20 )
    ^ 0
}
