// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `e` takes `m`'s value where `c` holds; `m` is gone from there on. A closure
// that gives `m` another value leaves `e` what it took, whenever it was made,
// however often it runs, and whatever it does with the new value.
// map: §7.6 | A2 | runs-clean | - | an owner a join's binding took over for good answers for its next value only (AGORA-1668)
$ `stdlib/core/string.nu`

: ~ i sum 0

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a text of its own, long enough ` ( nurl_str_int k ) ) ) }

@ read String t → v { = sum + * sum 10 - ( nurl_str_get ( string_data t ) 31 ) 48 }

@ eat sink String t → v { ( read t ) }

@ run ( @ v ) f → v { ( f ) }

@ made_after b c → v {
    : ~ String m ( mk 1 )
    : String e ? c m ( mk 2 )
    : ( @ v ) k \ → v { = m ( mk 3 ) }
    ( k )
    ( run k )
    ( read e )
}

@ made_before b c → v {
    : ~ String m ( mk 1 )
    : ( @ v ) k \ → v { = m ( mk 3 ) }
    : String e ? c m ( mk 2 )
    ( run k )
    ( eat e )
}

@ handed_on_there b c → v {
    : ~ String m ( mk 1 )
    : String e ? c m ( mk 2 )
    : ( @ v ) k \ → v { = m ( mk 3 ) ( eat m ) }
    ( run k )
    = m ( mk 4 )
    ( read e )
    ( read m )
}

// (`m` outlives `e` here, which only borrows it: `m` answers for its value.)
@ of_an_outer_block b c → v {
    : ~ String m ( mk 1 )
    {
        : String e ? c m ( mk 2 )
        : ( @ v ) k \ → v { = m ( mk 3 ) }
        ( read e )
        ( run k )
    }
    ( read m )
}

@ want i n s what → v {
    ? != sum n { ( nurl_eprintln ( nurl_str_cat4 `probe check failed: ` what ` read ` ( nurl_str_int sum ) ) ) } {}
    = sum 0
}

@ main → i {
    ( made_after T ) ( made_after F ) ( want 12 `made after` )
    ( made_before T ) ( made_before F ) ( want 12 `made before` )
    ( handed_on_there T ) ( handed_on_there F ) ( want 314324 `handed on there` )
    ( of_an_outer_block T ) ( of_an_outer_block F ) ( want 1323 `of an outer block` )
    ^ 0
}
