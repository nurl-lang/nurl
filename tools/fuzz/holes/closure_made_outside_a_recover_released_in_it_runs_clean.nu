// closure_made_outside_a_recover_released_in_it_runs_clean: a closure, a Vec of closures and a struct with a closure field, each made outside a `recover` and released inside it, own two captures; the first one's destructor panics. The second one's runs, and nothing is lost.
// Guard for AGORA-2026: what a closure's release runs is its environment's, wherever the closure was made (__ext_mark_env): its destructor keeps its journal where one may be released in a recover extent.
// main 19fb279bf: accepted, the captures after the one that panicked leaked and their destructors never ran.
// map: §7.2 | A2 | runs-clean | - | AGORA-2026 guard: a closure made outside a recover extent and released in it drops every capture, though one's destructor panics
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Bomb { String tag i boom }

% Drop Bomb {
    @ drop Bomb b → v {
        ( nurl_println ( string_data . b tag ) )
        ? == . b boom 1 { ( panic `in drop` ) } {}
    }
}

: Holder { i n ( @ i ) f }

@ bomb s tag i boom → Bomb { ^ @ Bomb { ( string_from tag ) boom } }

@ maker s one s two → ( @ i ) {
    : Bomb a ( bomb one 1 )
    : Bomb b ( bomb two 0 )
    ^ \ → i { ^ + . a boom . b boom }
}

@ eat sink ( @ i ) f → i { ^ ( f ) }

@ eat_all sink ( Vec ( @ i ) ) fs → i { ^ ( vec_len [( @ i )] fs ) }

@ eat_holder sink Holder h → i { ^ . h n }

@ main → i {
    : ~ i n 0
    : ( @ i ) f ( maker `closure.1` `closure.2` )
    : !v PanicInfo r1 ( recover \ → v { = n + n ( eat f ) } )
    : ~ ( Vec ( @ i ) ) fs ( vec_new [( @ i )] )
    ( vec_push [( @ i )] fs ( maker `vec.1` `vec.2` ) )
    : !v PanicInfo r2 ( recover \ → v { = n + n ( eat_all fs ) } )
    : Holder h @ Holder { 3 ( maker `field.1` `field.2` ) }
    : !v PanicInfo r3 ( recover \ → v { = n + n ( eat_holder h ) } )
    ^ n
}
