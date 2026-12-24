// tree_entry_that_views_another_entry_read_after_that_one_is_replaced: a BTree entry holding a view of another entry's String, that entry replaced, the tree read
// Closed (agora #1490): what goes into a tree's entry is remembered to be held there, a view of another entry among it; replacing that entry ends it.
// main 4d647ac5e: accepted; AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | rejected | - | agora #1490: an entry viewing another entry
$ `stdlib/core/string.nu`
$ `stdlib/std/btree.nu`

: Line { String buf s word }

@ mk i n → Line { : String b2 ( string_from `a line on the heap ` ) ( string_push_int b2 n ) : s w ( string_data b2 ) ^ @ Line { b2 w } }

@ main → i {
    : ( BTree i Line ) t ( btree_new [i Line] )
    ( btree_set [i Line] t 1 ( mk 1 ) \ i a i b2 → i { ^ - a b2 } )
    : s w ?? ( btree_get [i Line] t 1 \ i a i b2 → i { ^ - a b2 } ) { T l → . l word F → `` }
    ( btree_set [i Line] t 2 @ Line { ( string_from `another` ) w } \ i a i b2 → i { ^ - a b2 } )
    ( btree_set [i Line] t 1 ( mk 7 ) \ i a i b2 → i { ^ - a b2 } )
    ( btree_each [i Line] t \ i a Line l → v { ( nurl_println . l word ) } )
    ^ 0
}
