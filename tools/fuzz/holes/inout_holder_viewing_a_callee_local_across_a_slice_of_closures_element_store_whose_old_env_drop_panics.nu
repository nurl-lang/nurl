// map: §2.14 | A2 | rejected | - | review of github#2697 guard: an element store into a slice of closures releases the env it replaces, whose captures' drop may panic: an inout holder may not view a callee local across it
// Review of github#2697 (AGORA-1189): refused - the release of the replaced element's env runs `drop__Bomb`, a point a panic may unwind from, so `w` may not view `b` across the store
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: W { s v }

: Bomb { i boom }

% Drop Bomb {
    @ drop Bomb b → v {
        ? == . b boom 1 { ( panic `panic in an old env's capture` ) } {}
    }
}

@ mk i boom → ( @ v ) {
    : Bomb bb @ Bomb { boom }
    ^ \ → v { ( nurl_println ? == . bb boom 1 `one` `zero` ) }
}

@ fill inout W w → v {
    : [( @ v ) cs [( @ v ) | ( mk 1 ) ( mk 0 )]
    : String b ( string_from `the callee's local string, freed by the unwind, long enough` )
    : ~ i k 0
    = . cs k {
        = w @ W { ( string_data b ) }
        \ → v { ( nurl_println `new` ) }
    }
    = w @ W { `literal again` }
}

@ main → i {
    : ~ W w @ W { `literal` }
    : !v PanicInfo r ( recover \ → v { ( fill w ) } )
    ( nurl_println . w v )
    ^ 0
}
