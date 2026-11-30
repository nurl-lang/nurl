// btree_remove_comparator_panic_at_every_call_runs_clean: a `( BTree String Res )` of 64 heap-String keys; each key in turn is removed under `recover` with a comparator that panics at its k-th call, for every k; after each the tree holds every entry once and each `% Drop` value is dropped once.
// Guard for AGORA-1063: removing an inner node's key copied the predecessor (or successor) up into the inner node and then removed it from its leaf by a comparison-driven descent, the key in two nodes while `cmp` ran. A panic left it there: the tree's drop freed it twice. The predecessor and successor now leave their subtree by a descent that compares nothing.
// main 8d3baa3: accepted, heap-use-after-free in __bt_drop_rec at the tree's drop.
// map: §7.2 | B | runs-clean | - | AGORA-1063 guard: a comparator that panics at any call of btree_remove leaves the tree whole (every key found, the count right); every key and value dropped once
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/cmp.nu`

: ~ i g_left 0
: ~ i g_made 0
: ~ i g_dropped 0

: Res { i id }

% Drop Res { @ drop Res r → v { = g_dropped + g_dropped 1 } }

@ res i id → Res {
    = g_made + g_made 1
    ^ @ Res { id }
}

@ key i x → String {
    : String s ( string_from `a key long enough for the heap ` )
    ? < x 10 { ( string_push_str s `0` ) } {}
    ( string_push_int s x )
    ^ s
}

@ pcmp String a String b → i {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `comparator panics` ) } {}
    ^ ( cmp_string a b )
}

@ take ( BTree String Res ) m i x → v {
    : String probe ( key x )
    : ?Res got ( btree_remove [String Res] m probe \ String a String b → i { ^ ( pcmp a b ) } )
}

@ check ( BTree String Res ) m i gone i k → v {
    : ( @ i String String ) c \ String a String b → i { ^ ( cmp_string a b ) }
    : i want ? >= gone 0 63 64
    : ~ i bad ? != ( btree_len [String Res] m ) want 1 0
    : ~ i x 0
    ~ < x 64 {
        : String q ( key x )
        : ?Res got ( btree_get [String Res] m q c )
        ?? got {
            T r → { ? | == x gone != . r id x { = bad 1 } {} }
            F _ → { ? != x gone { = bad 1 } {} }
        }
        = x + x 1
    }
    // In order, and the order statistics right.
    : ~ i i 1
    ~ < i ( btree_len [String Res] m ) {
        : ?String a ( btree_key_at [String Res] m - i 1 )
        : ?String b ( btree_key_at [String Res] m i )
        ?? a { T sa → { ?? b { T sb → { ? >= ( cmp_string sa sb ) 0 { = bad 1 } {} } F _ → { = bad 1 } } } F _ → { = bad 1 } }
        = i + i 1
    }
    ? != bad 0 { ( nurl_println ( nurl_str_cat ( nurl_str_cat `TREE BROKEN removing ` ( nurl_str_int gone ) ) ( nurl_str_cat ` at k=` ( nurl_str_int k ) ) ) ) } {}
}

// Remove key x with a panic at comparison k; whether the removal finished.
@ round i x i k → b {
    : ( BTree String Res ) m ( btree_new [String Res] )
    : ( @ i String String ) c \ String a String b → i { ^ ( cmp_string a b ) }
    : ~ i q 0
    ~ < q 64 {
        : ?Res _p ( btree_set [String Res] m ( key % * q 37 64 ) ( res % * q 37 64 ) c )
        = q + q 1
    }
    = g_left k
    : !v PanicInfo r ( recover \ → v { ( take m x ) } )
    = g_left -1
    : ~ b done F
    ?? r { T _ → { = done T } F _ → {} }
    ( check m ? done x -1 k )
    ^ done
}

@ main → i {
    : ~ i rounds 0
    : ~ i x 0
    ~ < x 64 {
        : ~ i k 1
        : ~ b done F
        ~ ! done { = done ( round x k ) = k + k 1 = rounds + rounds 1 }
        = x + x 1
    }
    ( nurl_println ( nurl_str_cat `rounds: ` ( nurl_str_int rounds ) ) )
    ? == g_made g_dropped { ( nurl_println `every value dropped once` ) } { ( nurl_println ( nurl_str_cat `made - dropped: ` ( nurl_str_int - g_made g_dropped ) ) ) }
    ^ 0
}
