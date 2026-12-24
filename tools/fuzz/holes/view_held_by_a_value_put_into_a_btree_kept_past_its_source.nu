// view_held_by_a_value_put_into_a_btree_kept_past_its_source: agora #1490 — a struct holding a view of `t` is put into a BTree that outlives `t`, and read there after
// Closed: a value a call takes over as well as stores goes into the container with what it holds; the call had taken it before its store was judged, and what it held was no longer found there.
// main c2d72a573: accepted; AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | rejected | - | agora #1490: a view in a value a BTree took over, its source gone
$ `stdlib/core/string.nu`
$ `stdlib/std/btree.nu`

: V { String own s view }

@ main → i {
    : ( BTree i V ) d ( btree_new [i V] )
    { : String t ( string_from `a long string on the heap that dies` ) ( btree_set [i V] d 1 @ V { ( string_from `o` ) ( string_data t ) } \ i a i b → i { ^ - a b } ) }
    : s r ?? ( btree_get [i V] d 1 \ i a i b → i { ^ - a b } ) { T q → . q view F → `-` }
    ( nurl_println r )
    ^ 0
}
