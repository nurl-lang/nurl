// literal_element_copied_through_a_handle_clone_that_panics_under_recover_runs_clean: a slice literal and a struct literal whose later element (field) is a borrowed handle — a name, or a field of a binding — copied in by the handle's own `_clone`, which panics under `recover`; the element made before it is dropped once.
// Guard for the review of github#2697 (AGORA-1189): a name and a field read of a name counted as quiet, so the elements (fields) made before one were not journaled, and the copy's panic left them to no one.
// main 907f5b562: accepted, LeakSanitizer reports the element made first (the Tok and its String) in all three; the live count is off by one after each.
// map: §7.2 | A2 | runs-clean | - | review of github#2697 guard: an element or field copied through a handle's `_clone` that panics; what the literal made before it is dropped once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: ~ i g_live 0

// A package's handle: it owns a heap String, and its copy is its own code.
: Tok { String tag i id }

@ Tok_drop sink Tok t → v { = g_live - g_live 1 }

@ Tok_clone Tok t → Tok {
    ( panic `clone panics` )
    ^ @ Tok { ( string_from `never` ) . t id }
}

@ tok i id → Tok {
    = g_live + g_live 1
    ^ @ Tok { ( string_from `a tag long enough for the heap` ) id }
}

: Holder { Tok item i n }

: Pair { Tok a Tok b }

@ by_name Tok h → v {
    : [Tok xs [Tok | ( tok 1 ) h]
}

@ by_field Holder h → v {
    : [Tok xs [Tok | ( tok 2 ) . h item]
}

@ struct_by_name Tok h → v {
    : Pair p @ Pair { ( tok 3 ) h }
}

@ report s what i base ! v PanicInfo r → v {
    ?? r {
        T _ → { ( nurl_println ( nurl_str_cat what ` ran to its end` ) ) }
        F e → { ( nurl_println ( nurl_str_cat3 what `: ` ( string_data . e msg ) ) ) }
    }
    ? != g_live base { ( nurl_eprintln ( nurl_str_cat `probe check failed: live count off after ` what ) ) } {}
}

@ main → i {
    : Tok t ( tok 0 )
    : Holder h @ Holder { ( tok 9 ) 1 }
    : i base g_live
    : !v PanicInfo a ( recover \ → v { ( by_name t ) } )
    ( report `by_name` base a )
    : !v PanicInfo b ( recover \ → v { ( by_field h ) } )
    ( report `by_field` base b )
    : !v PanicInfo c ( recover \ → v { ( struct_by_name t ) } )
    ( report `struct_by_name` base c )
    ^ 0
}
