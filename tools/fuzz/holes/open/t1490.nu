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
