// map_set_hash_panic_at_every_call_during_rehash_runs_clean: 100 `map_set`s of heap-String keys and `% Drop` values into a `( HashMap String Res )` under `recover`, with a `hash_fn` that panics at its k-th call, for every k — the map grows 8 → 16 → … → 256 on the way, so the panic lands in every rehash at every entry; after each the map holds exactly the entries whose insert finished.
// Guard for AGORA-1063: __map_grow installed the new (empty) buffers and set the count to 0 before calling `hash_fn` on each old entry. A panic left every entry not yet moved in blocks nothing owned (leaked) and a map with `len == 0`. The new table is now built aside and installed last.
// main 8d3baa3: accepted, LeakSanitizer reports the keys and values; map_len 0 after the recover.
// map: §7.2 | B | runs-clean | - | AGORA-1063 guard: a hash_fn that panics at any call of map_set (in a rehash or a probe) leaves the map whole: every finished insert found, the count right; every key and value dropped once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`

: ~ i g_left 0
: ~ i g_made 0
: ~ i g_dropped 0
: ~ i g_done 0

: Res { String tag i id }

% Drop Res { @ drop Res r → v { = g_dropped + g_dropped 1 } }

@ res i id → Res {
    = g_made + g_made 1
    ^ @ Res { ( string_from `a value long enough for the heap` ) id }
}

@ key i x → String {
    : String s ( string_from `a key long enough for the heap ` )
    ( string_push_int s x )
    ^ s
}

@ phash String s → i {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `hash_fn panics` ) } {}
    ^ ( hash_string ( string_data s ) )
}

@ fill ( HashMap String Res ) m → v {
    : ~ i q 0
    ~ < q 100 {
        : ?Res _p ( map_set [String Res] m ( key q ) ( res q ) \ String s → i { ^ ( phash s ) } \ String a String b → b { ^ ( string_eq a b ) } )
        = g_done + g_done 1
        = q + q 1
    }
}

@ round i k → b {
    : ( HashMap String Res ) m ( map_new [String Res] )
    = g_left k
    = g_done 0
    : !v PanicInfo r ( recover \ → v { ( fill m ) } )
    = g_left -1
    : ~ b done F
    ?? r { T _ → { = done T } F _ → {} }
    : ( @ i String ) h \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) e \ String a String b → b { ^ ( string_eq a b ) }
    : ~ i bad ? != ( map_len [String Res] m ) g_done 1 0
    : ~ i x 0
    ~ < x 100 {
        : String q ( key x )
        : b has ( map_contains [String Res] m q h e )
        ? != has < x g_done { = bad 1 } {}
        = x + x 1
    }
    // The map still takes inserts and grows.
    : ?Res _p ( map_set [String Res] m ( key 1000 ) ( res 1000 ) h e )
    ? != bad 0 { ( nurl_println ( nurl_str_cat `MAP BROKEN at k=` ( nurl_str_int k ) ) ) } {}
    ^ done
}

@ main → i {
    : ~ i k 1
    : ~ b done F
    ~ ! done { = done ( round k ) = k + k 1 }
    ( nurl_println ( nurl_str_cat `swept hash calls: ` ( nurl_str_int - k 1 ) ) )
    ? == g_made g_dropped { ( nurl_println `every value dropped once` ) } { ( nurl_println ( nurl_str_cat `made - dropped: ` ( nurl_str_int - g_made g_dropped ) ) ) }
    ^ 0
}
