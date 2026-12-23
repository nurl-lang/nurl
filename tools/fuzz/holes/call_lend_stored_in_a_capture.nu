// call_lend_stored_in_a_capture: a closure that stores what a call lends out of its own enum, an option, in a captured binding took the whole enum over for it: the enum's other payload leaked.
// The capture gets a copy, and the enum releases both of its payloads.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: `= out ( pick e )` in a closure, `out` a captured option and `e` the closure's own enum
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Pair { None Two ? String ? String }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ wrap → ?String { ^ @ ?String { T ( txt ) } }

@ pick Pair p → ?String { ?? p { None → {} Two a b → { ^ b } } ^ @ ?String { F } }

@ size ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ main → i {
    : ~ ? String out @ ?String { F }
    : ( @ v ) f \ → v {
        : Pair e @ Pair { Two ( wrap ) ( wrap ) }
        : ?String s ( pick e )
        = out s
    }
    ( f )
    ( f )
    ( nurl_println_int ( size out ) )
    ^ 0
}
