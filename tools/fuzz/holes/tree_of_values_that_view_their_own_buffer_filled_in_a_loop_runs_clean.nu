// tree_of_values_that_view_their_own_buffer_filled_in_a_loop_runs_clean: entries of a BTree and an OrdMap, each a struct with a String and a view of it, put in and replaced in a loop, then read
// Closed (agora #1490): what an entry holds of itself is remembered where it went, and goes with the entry a library function replaces: no part of the tree views what the call changes in another part.
// main 4d647ac5e: runs clean; the fix of agora #1490 had refused it.
// map: §2.10 | A2 | runs-clean | - | agora #1490: entries that view themselves
$ `stdlib/core/string.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/ordmap.nu`

: Line { String buf s word }

@ mk i n → Line { : String b2 ( string_from `a line on the heap ` ) ( string_push_int b2 n ) : s w ( string_data b2 ) ^ @ Line { b2 w } }

@ less i a i b2 → i { ^ - a b2 }

@ main → i {
    : ( BTree i Line ) t ( btree_new [i Line] )
    : ( OrdMap i Line ) o ( ordmap_new [i Line] )
    : ~ i k 0
    ~ < k 40 {
        : Line l ( mk k )
        ( btree_set [i Line] t % k 9 l \ i a i b2 → i { ^ ( less a b2 ) } )
        ( ordmap_set [i Line] o % k 7 ( mk k ) \ i a i b2 → i { ^ ( less a b2 ) } )
        = k + k 1
    }
    : ~ i n 0
    ( btree_each [i Line] t \ i a Line l → v { = n + n ( nurl_str_len . l word ) } )
    ? != n 189 { ( nurl_eprintln `probe check failed: a word is not its line's` ) ^ 1 } {}
    // The map holds the last line of each rest by seven: 33 to 39.
    : ~ i right 0
    = k 33
    ~ < k 40 {
        : Line want ( mk k )
        ?? ( ordmap_get [i Line] o % k 7 \ i a i b2 → i { ^ ( less a b2 ) } ) {
            T l → { ? != 0 ( nurl_str_eq . l word . want word ) { = right + right 1 } {} }
            F → {}
        }
        = k + k 1
    }
    ? != right 7 { ( nurl_eprintln `probe check failed: a word of the map is not its line's` ) ^ 1 } {}
    ^ 0
}
