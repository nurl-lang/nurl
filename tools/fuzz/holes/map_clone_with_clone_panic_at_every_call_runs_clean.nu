// map_clone_with_clone_panic_at_every_call_runs_clean: `map_clone_with` of a 40-entry `( HashMap String Res )` whose `clone_k` / `clone_v` panic at their k-th call, under `recover`, for every k; each partial clone is dropped whole and only once, and no destructor runs on a value never made.
// Guard for AGORA-1063: map_clone_with marked a slot occupied before its key and value were cloned into it. A panic in `clone_k` / `clone_v` left an occupied slot of zero bytes: the clone's drop ran the `% Drop` destructor on it, on a value never made. A slot's two copies are now this frame's own until both exist, and the slot is marked and counted last.
// main 8d3baa3: accepted and ran clean under ASan (a destructor on zero bytes reaches no memory here), but printed `DESTRUCTOR RAN ON ZEROS`: 80 destructor runs on values never made. compiler/tests/closure_panic_mid_library_move.nu checks that count against its golden; this probe keeps the partial clone's keys and values under LSan.
// map: §7.2 | B | runs-clean | - | AGORA-1063 guard: a clone_k / clone_v that panics at any call of map_clone_with; the partial clone drops what was made, each once, and nothing else
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`

: ~ i g_left 0
: ~ i g_made 0
: ~ i g_dropped 0
: ~ i g_zero 0

: Res { String tag i id }

% Drop Res {
    @ drop Res r → v {
        = g_dropped + g_dropped 1
        ? == . r id 0 { = g_zero + g_zero 1 } {}
    }
}

@ res i id → Res {
    = g_made + g_made 1
    ^ @ Res { ( string_from `a value long enough for the heap` ) id }
}

@ key i x → String {
    : String s ( string_from `a key long enough for the heap ` )
    ( string_push_int s x )
    ^ s
}

@ tick → v {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `clone panics` ) } {}
}

@ dup ( HashMap String Res ) m → v {
    : ( HashMap String Res ) c ( map_clone_with [String Res] m \ String s → String { ( tick ) ^ ( string_clone s ) } \ Res r → Res { ( tick ) ^ ( res . r id ) } )
}

@ main → i {
    : ( @ i String ) h \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) e \ String a String b → b { ^ ( string_eq a b ) }
    : ( HashMap String Res ) m ( map_new [String Res] )
    // ids 1..40: a destructor that sees id 0 ran on a value nobody made.
    : ~ i q 1
    ~ <= q 40 { : ?Res _p ( map_set [String Res] m ( key q ) ( res q ) h e ) = q + q 1 }
    : ~ i k 1
    : ~ b done F
    ~ ! done {
        = g_left k
        : !v PanicInfo r ( recover \ → v { ( dup m ) } )
        = g_left -1
        ?? r { T _ → { = done T } F _ → {} }
        = k + k 1
    }
    ( nurl_println ( nurl_str_cat `swept clone calls: ` ( nurl_str_int - k 1 ) ) )
    ? == ( map_len [String Res] m ) 40 { ( nurl_println `source intact` ) } { ( nurl_println `SOURCE CHANGED` ) }
    ? == g_zero 0 { ( nurl_println `no destructor on a value never made` ) } { ( nurl_println `DESTRUCTOR RAN ON ZEROS` ) }
    ? == g_made + g_dropped 40 { ( nurl_println `every clone dropped once` ) } { ( nurl_println ( nurl_str_cat `made - dropped - 40: ` ( nurl_str_int - - g_made g_dropped 40 ) ) ) }
    ^ 0
}
