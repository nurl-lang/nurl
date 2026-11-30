// btree_remove_comparator_panics_under_recover_runs_clean: `btree_remove` from a BTree of heap-String keys and values whose comparator panics under `recover` at its k-th call, for every k and every key of a 64-entry tree, and for every 23rd key of a 600-entry one (three levels); after each recover every key is still found, the count is right and the keys come out in order.
// Guard for AGORA-1063: an entry removed from an inner node is replaced by its predecessor or successor taken out of its subtree first, by a descent that calls no comparator (__bt_pop_max / __bt_pop_min); the comparator runs only on the way down, before a level changes anything. Before, the predecessor was copied up first and then removed from its leaf by a search on the comparator, so a panic there left the key in two nodes.
// main 8d3baa3: accepted; heap-use-after-free in __bt_drop_rec at the tree's drop (SEGV in the default build).
// map: §6.4 | B | runs-clean | - | AGORA-1063 guard: a btree_remove comparator that panics under recover leaves the tree whole, each entry once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/cmp.nu`

@ key i x → String {
    : String s ( string_from `key-long-enough-for-the-heap-` )
    ( string_push_str s ( nurl_str_int + x 1000000000 ) )
    ^ s
}

@ build i n → ( BTree String String ) {
    : ( BTree String String ) m ( btree_new [String String] )
    : ~ i k 0
    ~ < k n {
        : i j % * k 37 n
        : ?String _p ( btree_set [String String] m ( key j ) ( key + j 5000 ) \ String a String b → i { ^ ( cmp_string a b ) } )
        = k + k 1
    }
    ^ m
}

// Remove key `t`, the comparator panicking on call `at` (0: never);
// gives the number of calls made.
@ run ( BTree String String ) m i t i at → i {
    : ( Box i ) calls ( box_new [i] 0 )
    : !v PanicInfo r ( recover \ → v {
        : ?String got ( btree_remove [String String] m ( key t ) \ String a String b → i {
            ( box_set [i] calls + ( box_get [i] calls ) 1 )
            ? == ( box_get [i] calls ) at { ( panic `comparator panics` ) } {}
            ^ ( cmp_string a b )
        } )
    } )
    ^ ( box_get [i] calls )
}

// Every key but `gone` (-1: none) is found, the count is right, and the
// keys come out in order.
@ intact ( BTree String String ) m i n i gone → i {
    : i want ? < gone 0 n - n 1
    ? != ( btree_len [String String] m ) want { ^ 0 } {}
    : ~ i k 0
    ~ < k n {
        // (each key still found holds the value build gave it: a removal
        // that swapped two entries' values would keep keys and order)
        : ?String got ( btree_get [String String] m ( key k ) \ String a String b → i { ^ ( cmp_string a b ) } )
        ?? got {
            T v → {
                ? == k gone { ^ 0 } {}
                ? ! ( string_eq v ( key + k 5000 ) ) { ^ 0 } {}
            }
            F _ → { ? != k gone { ^ 0 } {} }
        }
        = k + k 1
    }
    : ~ i j 0
    ~ < + j 1 want {
        : ?String a ( btree_key_at [String String] m j )
        : ?String b ( btree_key_at [String String] m + j 1 )
        : String sa ?? a { T x → x F → ( string_from `` ) }
        : String sb ?? b { T x → x F → ( string_from `` ) }
        ? >= ( cmp_string sa sb ) 0 { ^ 0 } {}
        = j + j 1
    }
    ^ 1
}

@ sweep i n i step → i {
    : ~ i bad 0
    : ~ i runs 0
    : ~ i t 0
    ~ < t n {
        : ( BTree String String ) probe ( build n )
        : i total ( run probe t 0 )
        ? == ( intact probe n t ) 0 { = bad + bad 1 } {}
        : ~ i at 1
        ~ <= at total {
            : ( BTree String String ) m ( build n )
            : i _c ( run m t at )
            // the call that panicked was before the entry left: still there
            ? == ( intact m n -1 ) 0 { = bad + bad 1 } {}
            = runs + runs 1
            = at + at 1
        }
        = t + t step
    }
    ( nurl_print `n=` ) ( nurl_print_int n ) ( nurl_print ` runs=` ) ( nurl_print_int runs ) ( nurl_print ` bad=` ) ( nurl_println_int bad )
    ^ bad
}

@ main → i {
    : i bad + ( sweep 64 1 ) ( sweep 600 23 )
    ? == bad 0 { ( nurl_println `every panic left the tree whole` ) } { ( nurl_eprintln `probe check failed: entries lost or duplicated` ) }
    ^ 0
}
