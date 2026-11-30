// set_add_hash_panic_at_every_call_during_rehash_runs_clean: 100 `set_add`s of heap Strings into a `( Set String )` under `recover`, with a `hash_fn` that panics at its k-th call, for every k (the set grows 8 → … → 256 on the way); after each the set holds exactly the keys whose add finished.
// Guard for AGORA-1063: __set_grow, as __map_grow, installed empty buffers and zeroed the count before hashing the old keys; a panic leaked every key not yet moved and left `len == 0`. The new table is now built aside and installed last.
// main 8d3baa3: accepted, LeakSanitizer reports the keys; set_len 0 after the recover.
// map: §7.2 | B | runs-clean | - | AGORA-1063 guard: a hash_fn that panics at any call of set_add leaves the set whole: every finished add found, the count right; every key dropped once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`

: ~ i g_left 0
: ~ i g_done 0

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

@ fill ( Set String ) st → v {
    : ~ i q 0
    ~ < q 100 {
        : b _a ( set_add [String] st ( key q ) \ String s → i { ^ ( phash s ) } \ String a String b → b { ^ ( string_eq a b ) } )
        = g_done + g_done 1
        = q + q 1
    }
}

@ round i k → b {
    : ( Set String ) st ( set_new [String] )
    = g_left k
    = g_done 0
    : !v PanicInfo r ( recover \ → v { ( fill st ) } )
    = g_left -1
    : ~ b done F
    ?? r { T _ → { = done T } F _ → {} }
    : ( @ i String ) h \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) e \ String a String b → b { ^ ( string_eq a b ) }
    : ~ i bad ? != ( set_len [String] st ) g_done 1 0
    : ~ i x 0
    ~ < x 100 {
        : String q ( key x )
        : b has ( set_contains [String] st q h e )
        ? != has < x g_done { = bad 1 } {}
        = x + x 1
    }
    : b _a ( set_add [String] st ( key 1000 ) h e )
    ? != bad 0 { ( nurl_println ( nurl_str_cat `SET BROKEN at k=` ( nurl_str_int k ) ) ) } {}
    ^ done
}

@ main → i {
    : ~ i k 1
    : ~ b done F
    ~ ! done { = done ( round k ) = k + k 1 }
    ( nurl_println ( nurl_str_cat `swept hash calls: ` ( nurl_str_int - k 1 ) ) )
    ^ 0
}
