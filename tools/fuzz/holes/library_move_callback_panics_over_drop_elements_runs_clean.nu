// library_move_callback_panics_over_drop_elements_runs_clean: the AGORA-1063 shapes over elements with a `% Drop` destructor — `sort_by` (insertion, partition and merge paths), `btree_remove`, and a `map_set` / `set_add` that rehashes — the caller's closure panicking under `recover` at its k-th call, for every k; each element's destructor reads its own Box, so an element dropped twice is a double free and one lost is a leak.
// Guard for AGORA-1063: whenever the caller's closure runs, the container holds each of its elements exactly once (see sort_by_comparator_panics_under_recover_keeps_a_permutation_runs_clean, btree_remove_comparator_panics_under_recover_runs_clean, hashmap_and_set_rehash_hash_panics_under_recover_runs_clean).
// main 8d3baa3: accepted; attempting double-free / heap-use-after-free of a Res's Box, and leaks.
// map: §6.4 | B | runs-clean | - | AGORA-1063 guard: sort_by / btree_remove / map and set rehash whose closure panics drop each % Drop element exactly once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`

: Res { ( Box i ) id String tag }

% Drop Res {
    @ drop Res r → v { ? == ( box_get [i] . r id ) -1 { ( nurl_println `never` ) } {} }
}

@ res i id → Res { ^ @ Res { ( box_new [i] id ) ( string_from `a tag long enough for the heap` ) } }

@ rid Res r → i { ^ ( box_get [i] . r id ) }

@ rcmp Res a Res b → i { ^ - ( rid a ) ( rid b ) }

// Panics on the `at`-th call it counts in `calls`.
@ tick ( Box i ) calls i at → v {
    ( box_set [i] calls + ( box_get [i] calls ) 1 )
    ? == ( box_get [i] calls ) at { ( panic `callback panics` ) } {}
}

@ sort_run i n i sorted i at → i {
    : ( Vec Res ) v ( vec_new [Res] )
    : ~ i k 0
    ~ < k n { ( vec_push [Res] v ( res ? < k sorted k % * + k 13 2654435761 1000003 ) ) = k + k 1 }
    : ( Box i ) calls ( box_new [i] 0 )
    : !v PanicInfo r ( recover \ → v { ( sort_by [Res] v \ Res a Res b → i { ( tick calls at ) ^ ( rcmp a b ) } ) } )
    ^ ( box_get [i] calls )
}

@ bt_run i n i t i at → i {
    : ( BTree Res i ) m ( btree_new [Res i] )
    : ~ i k 0
    ~ < k n { : ?i _p ( btree_set [Res i] m ( res % * k 37 n ) k \ Res a Res b → i { ^ ( rcmp a b ) } ) = k + k 1 }
    : ( Box i ) calls ( box_new [i] 0 )
    : Res probe ( res t )
    : !v PanicInfo r ( recover \ → v { : ?i _g ( btree_remove [Res i] m probe \ Res a Res b → i { ( tick calls at ) ^ ( rcmp a b ) } ) } )
    ^ ( box_get [i] calls )
}

@ map_run i n i at → i {
    : ( HashMap i Res ) m ( map_new [i Res] )
    : ~ i k 0
    ~ < k n { : ?Res _p ( map_set [i Res] m k ( res k ) \ i x → i { ^ ( hash_int x ) } \ i a i b → b { ^ == a b } ) = k + k 1 }
    : ( Set Res ) st ( set_new [Res] )
    = k 0
    ~ < k n { : b _a ( set_add [Res] st ( res k ) \ Res x → i { ^ ( hash_int ( rid x ) ) } \ Res a Res b → b { ^ == ( rid a ) ( rid b ) } ) = k + k 1 }
    : ( Box i ) calls ( box_new [i] 0 )
    : !v PanicInfo r ( recover \ → v { : ?Res _q ( map_set [i Res] m n ( res n ) \ i x → i { ( tick calls at ) ^ ( hash_int x ) } \ i a i b → b { ^ == a b } ) } )
    : ( Box i ) calls2 ( box_new [i] 0 )
    : !v PanicInfo r2 ( recover \ → v { : b _b ( set_add [Res] st ( res n ) \ Res x → i { ( tick calls2 at ) ^ ( hash_int ( rid x ) ) } \ Res a Res b → b { ^ == ( rid a ) ( rid b ) } ) } )
    ^ ( box_get [i] calls )
}

@ main → i {
    : i t1 ( sort_run 16 0 0 )
    : ~ i at 1
    ~ <= at t1 { : i _c ( sort_run 16 0 at ) = at + at 1 }
    : i t2 ( sort_run 100 80 0 )
    = at 1
    ~ <= at t2 { : i _c ( sort_run 100 80 at ) = at + at 1 }
    : ~ i t 0
    ~ < t 64 {
        : i t3 ( bt_run 64 t 0 )
        = at 1
        ~ <= at t3 { : i _c ( bt_run 64 t at ) = at + at 1 }
        = t + t 5
    }
    : i t4 ( map_run 11 0 )
    = at 1
    ~ <= at t4 { : i _c ( map_run 11 at ) = at + at 1 }
    ( nurl_println `ran clean` )
    ^ 0
}
