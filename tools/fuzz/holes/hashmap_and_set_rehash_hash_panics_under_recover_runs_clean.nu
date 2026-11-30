// hashmap_and_set_rehash_hash_panics_under_recover_runs_clean: a `map_set` / `set_add` that grows a HashMap or a Set of heap Strings (8 → 16, 16 → 32, 32 → 64, 128 → 256 slots) whose `hash_fn` panics under `recover` at its k-th call, for every k; after each recover every entry set before is found with its value and the count is right.
// Guard for AGORA-1063: __map_grow and __set_grow build the new buffers in their own frame and install them only once every entry is in, so whenever `hash_fn` runs the table is the table it was. Before, the new buffers went in first with the count 0, and a panic left every entry not yet moved nobody's.
// main 8d3baa3: accepted; the map's count is 0 and its entries are missing after the recover, LeakSanitizer reports their keys and values.
// map: §6.4 | B | runs-clean | - | AGORA-1063 guard: a hash_fn that panics during a HashMap / Set rehash leaves the table as it was
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`

@ key i x → String {
    : String s ( string_from `key-long-enough-for-the-heap-` )
    ( string_push_str s ( nurl_str_int + x 1000000000 ) )
    ^ s
}

@ h String s → i { ^ ( hash_string ( string_data s ) ) }

@ e String a String b → b { ^ ( string_eq a b ) }

// A map of `n` entries, then one more set with `hash_fn` panicking on
// call `at` (0: never); gives the calls made.
@ map_run i n i at → i {
    : ( HashMap String String ) m ( map_new [String String] )
    : ~ i k 0
    ~ < k n {
        : ?String _p ( map_set [String String] m ( key k ) ( key + k 7000 ) \ String s → i { ^ ( h s ) } \ String a String b → b { ^ ( e a b ) } )
        = k + k 1
    }
    : ( Box i ) calls ( box_new [i] 0 )
    : !v PanicInfo r ( recover \ → v {
        : ?String _q ( map_set [String String] m ( key n ) ( key + n 7000 ) \ String s → i {
            ( box_set [i] calls + ( box_get [i] calls ) 1 )
            ? == ( box_get [i] calls ) at { ( panic `hash panics` ) } {}
            ^ ( h s )
        } \ String a String b → b { ^ ( e a b ) } )
    } )
    // every entry set before is still there, the count right
    : ~ i bad 0
    : i want ? == at 0 + n 1 ? > at ( box_get [i] calls ) + n 1 n
    ? != ( map_len [String String] m ) want { = bad 1 } {}
    = k 0
    ~ < k n {
        : ?String got ( map_get [String String] m ( key k ) \ String s → i { ^ ( h s ) } \ String a String b → b { ^ ( e a b ) } )
        ?? got { T v → { ? ! ( string_eq v ( key + k 7000 ) ) { = bad 1 } {} } F _ → { = bad 1 } }
        = k + k 1
    }
    ? bad { ( nurl_eprintln `probe check failed: map entries or count wrong after the panic` ) } {}
    ^ ? bad -1 ( box_get [i] calls )
}

@ set_run i n i at → i {
    : ( Set String ) st ( set_new [String] )
    : ~ i k 0
    ~ < k n {
        : b _a ( set_add [String] st ( key k ) \ String s → i { ^ ( h s ) } \ String a String b → b { ^ ( e a b ) } )
        = k + k 1
    }
    : ( Box i ) calls ( box_new [i] 0 )
    : !v PanicInfo r ( recover \ → v {
        : b _b ( set_add [String] st ( key n ) \ String s → i {
            ( box_set [i] calls + ( box_get [i] calls ) 1 )
            ? == ( box_get [i] calls ) at { ( panic `hash panics` ) } {}
            ^ ( h s )
        } \ String a String b → b { ^ ( e a b ) } )
    } )
    : ~ i bad 0
    : i want ? == at 0 + n 1 ? > at ( box_get [i] calls ) + n 1 n
    ? != ( set_len [String] st ) want { = bad 1 } {}
    = k 0
    ~ < k n {
        ? ! ( set_contains [String] st ( key k ) \ String s → i { ^ ( h s ) } \ String a String b → b { ^ ( e a b ) } ) { = bad 1 } {}
        = k + k 1
    }
    ? bad { ( nurl_eprintln `probe check failed: set entries or count wrong after the panic` ) } {}
    ^ ? bad -1 ( box_get [i] calls )
}

@ main → i {
    : ~ i bad 0
    : ~ i runs 0
    // 6 entries: the 7th set grows 8 → 16; 12: 16 → 32; 96: 128 → 256.
    : ( Vec i ) sizes ( vec_new [i] )
    ( vec_push [i] sizes 5 ) ( vec_push [i] sizes 11 ) ( vec_push [i] sizes 23 ) ( vec_push [i] sizes 95 )
    : ~ i s 0
    ~ < s ( vec_len [i] sizes ) {
        : i n ( vec_at [i] sizes s )
        // (a baseline run that fails is a failure too, not a sweep skipped)
        : i total ( map_run n 0 )
        ? < total 0 { = bad + bad 1 } {}
        : ~ i at 1
        ~ <= at total { ? < ( map_run n at ) 0 { = bad + bad 1 } {} = runs + runs 1 = at + at 1 }
        : i total2 ( set_run n 0 )
        ? < total2 0 { = bad + bad 1 } {}
        = at 1
        ~ <= at total2 { ? < ( set_run n at ) 0 { = bad + bad 1 } {} = runs + runs 1 = at + at 1 }
        = s + s 1
    }
    ( nurl_print `runs=` ) ( nurl_print_int runs ) ( nurl_print ` bad=` ) ( nurl_println_int bad )
    ? > bad 0 { ( nurl_eprintln `probe check failed: a rehash left entries or a count wrong` ) } {}
    ^ 0
}
