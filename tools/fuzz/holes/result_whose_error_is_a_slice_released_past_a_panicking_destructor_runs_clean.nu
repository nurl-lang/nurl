// result_whose_error_is_a_slice_released_past_a_panicking_destructor_runs_clean: AGORA-1963 (review of github#3994) — a slice of results whose error is a slice, `[!i [Bomb`, released under `recover` while one element's destructor panics: the error was read out of the type's spelling at a blank, so the release was the plain loop, which stops at the panic. The elements after it leaked.
// map: §7.2 | A2 | runs-clean | - | AGORA-1963: whether a value's release runs code is asked of its error whatever the error's type is
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: ~ i g_drops 0

: Bomb { String tag i boom }

% Drop Bomb {
    @ drop Bomb b → v {
        = g_drops + g_drops 1
        ? == . b boom 1 { ( panic `boom` ) } {}
    }
}

@ bomb i boom → Bomb { ^ @ Bomb { ( string_from `a text long enough for the heap` ) boom } }

@ err i boom → !i [Bomb { ^ @ !i [Bomb { F [Bomb | ( bomb 0 ) ( bomb boom )] } }

@ ok i boom → ![Bomb i { ^ @ ![Bomb i { T [Bomb | ( bomb 0 ) ( bomb boom )] } }

@ errs → v { : [! i [Bomb xs [! i [Bomb | ( err 0 ) ( err 1 ) ( err 0 )] ( nurl_println `made` ) }

@ oks → v { : [! [Bomb i xs [! [Bomb i | ( ok 0 ) ( ok 1 ) ( ok 0 )] ( nurl_println `made` ) }

@ report ! v PanicInfo r i drops → v {
    ?? r { T _ → { ( nurl_eprintln `probe check failed: no panic` ) } F e → { ( nurl_println ( string_data . e msg ) ) } }
    ( nurl_println_int g_drops )
    ? != g_drops drops { ( nurl_eprintln `probe check failed: wrong drop count` ) } {}
}

@ main → i {
    ( report ( recover \ → v { ( oks ) } ) 6 )
    ( report ( recover \ → v { ( errs ) } ) 12 )
    ^ 0
}
