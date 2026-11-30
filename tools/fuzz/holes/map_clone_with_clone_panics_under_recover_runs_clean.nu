// map_clone_with_clone_panics_under_recover_runs_clean: `map_clone_with` of a map (with a tombstone) whose values have a `% Drop` destructor, `clone_k` or `clone_v` panicking under `recover` at its k-th call, for every k.
// Guard for AGORA-1063: both clones are the frame's own until they go into their slot together, the state byte and the count last, so the copy the unwind drops holds exactly the entries made. Before, the state went in first: a panic left a slot marked occupied over bytes never written, and the copy's drop ran the destructor on them (here a read through a null Box).
// main 8d3baa3: accepted; SEGV in __map_release (the destructor of a value never made).
// map: §6.4 | B | runs-clean | - | AGORA-1063 guard: map_clone_with whose clone closure panics leaves a copy holding exactly the entries it made
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/hashmap.nu`

: Res { ( Box i ) fd String tag }

% Drop Res {
    // (a Res never made is zero bytes: its Box is null, and this read faults)
    @ drop Res r → v { ? == ( box_get [i] . r fd ) -1 { ( nurl_println `never` ) } {} }
}

@ res i fd → Res { ^ @ Res { ( box_new [i] fd ) ( string_from `a tag long enough for the heap` ) } }

@ key i x → String {
    : String s ( string_from `key-long-enough-for-the-heap-` )
    ( string_push_str s ( nurl_str_int + x 1000000000 ) )
    ^ s
}

// Clone a map of `n` entries, `clone_k` (which 0) or `clone_v` (which 1)
// panicking on its call `at` (0: never); gives the calls it made.
@ run i n i which i at → i {
    : ( HashMap String Res ) m ( map_new [String Res] )
    : ~ i k 0
    ~ < k n {
        : ?Res _p ( map_set [String Res] m ( key k ) ( res + k 1 ) \ String s → i { ^ ( hash_string ( string_data s ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
        = k + k 1
    }
    // a tombstone too
    : String k0 ( key 0 )
    : ?Res _r ( map_remove [String Res] m k0 \ String s → i { ^ ( hash_string ( string_data s ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
    : ( Box i ) kc ( box_new [i] 0 )
    : ( Box i ) vc ( box_new [i] 0 )
    : !v PanicInfo r ( recover \ → v {
        : ( HashMap String Res ) c ( map_clone_with [String Res] m \ String s → String {
            ( box_set [i] kc + ( box_get [i] kc ) 1 )
            ? & == which 0 == ( box_get [i] kc ) at { ( panic `clone_k panics` ) } {}
            ^ ( string_clone s )
        } \ Res x → Res {
            ( box_set [i] vc + ( box_get [i] vc ) 1 )
            ? & == which 1 == ( box_get [i] vc ) at { ( panic `clone_v panics` ) } {}
            ^ ( res ( box_get [i] . x fd ) )
        } )
        ? != ( map_len [String Res] c ) - n 1 { ( nurl_eprintln `probe check failed: the clone's count is wrong` ) } {}
    } )
    ^ ( box_get [i] kc )
}

@ main → i {
    : i total ( run 20 0 0 )
    : ~ i at 1
    ~ <= at total { : i _c ( run 20 0 at ) : i _d ( run 20 1 at ) = at + at 1 }
    ( nurl_print `runs=` ) ( nurl_println_int total )
    ^ 0
}
