// maps — integer and String maps filled, read, thinned out and walked.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`
$ `stdlib/std/btree.nu`

@ step u64 x → u64 { ^ + * x 6364136223846793005 1442695040888963407 }

@ key_of i k → String {
    : String t ( string_from `user:` )
    ( string_push_int t k )
    ( string_push_str t `:session` )
    ^ t
}

@ main → i {
    : ( @ i i ) hi \ i x → i { ^ ( hash_int x ) }
    : ( @ b i i ) ei \ i a i b → b { ^ ( eq_int a b ) }
    : ( HashMap i i ) m ( map_new [i i] )
    : ~ u64 x 1
    : ~ i k 0
    ~ < k 1000000 {
        = x ( step x )
        : i key # i >> x 40
        : i old ?? ( map_get [i i] m key hi ei ) { T v → v F → 0 }
        ( map_set [i i] m key + old 1 hi ei )
        = k + k 1
    }
    : ~ i hits 0
    = k 0
    ~ < k 2000000 {
        ?? ( map_get [i i] m k hi ei ) { T v → { = hits + hits v } F → {} }
        = k + k 1
    }
    = k 0
    ~ < k 2000000 { ( map_remove [i i] m k hi ei ) = k + k 3 }
    : i left ( map_fold [i i i] m 0 \ i acc i key i v → i { ^ + acc * v & key 1023 } )

    : ( @ i String ) hs \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) es \ String a String b → b { ^ ( string_eq a b ) }
    : ( HashMap String i ) sm ( map_new [String i] )
    = k 0
    ~ < k 300000 { ( map_set [String i] sm ( key_of k ) k hs es ) = k + k 1 }
    : ~ i found 0
    = k 0
    ~ < k 600000 {
        = x ( step x )
        : String q ( key_of # i % >> x 33 500000 )
        ?? ( map_get [String i] sm q hs es ) { T v → { = found + found & v 7 } F → {} }
        = k + k 1
    }

    : ( BTree i i ) bt ( btree_new [i i] )
    : ( @ i i i ) ci \ i a i b → i { ^ ? < a b -1 ? > a b 1 0 }
    = k 0
    ~ < k 300000 { = x ( step x ) ( btree_set [i i] bt # i >> x 34 k ci ) = k + k 1 }
    : ~ i ord 0
    ( btree_each [i i] bt \ i key i v → v { = ord & + * ord 31 key 1152921504606846975 } )

    ( nurl_print_int ( map_len [i i] m ) ) ( nurl_print ` ` ) ( nurl_print_int hits )
    ( nurl_print ` ` ) ( nurl_print_int left ) ( nurl_print ` ` ) ( nurl_print_int ( map_len [String i] sm ) )
    ( nurl_print ` ` ) ( nurl_print_int found ) ( nurl_print ` ` ) ( nurl_println_int ord )
    ^ 0
}
