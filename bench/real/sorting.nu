// sorting — integers, Strings and records put in order, then looked up.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`

: Rec { i id f weight String name }

@ step u64 x → u64 { ^ + * x 6364136223846793005 1442695040888963407 }

@ main → i {
    : ~ u64 x 7
    : ( Vec i ) ints ( vec_new [i] )
    : ~ i k 0
    ~ < k 1000000 { = x ( step x ) ( vec_push [i] ints # i >> x 20 ) = k + k 1 }
    ( sort_by [i] ints \ i a i b → i { ^ ? < a b -1 ? > a b 1 0 } )
    : ( Vec String ) names ( vec_new [String] )
    = k 0
    ~ < k 200000 {
        = x ( step x )
        : String t ( string_from `name-` )
        ( string_push_int t # i >> x 40 )
        ( vec_push [String] names t )
        = k + k 1
    }
    ( sort_by [String] names \ String a String b → i { ^ ( nurl_str_cmp ( string_data a ) ( string_data b ) ) } )
    : ( Vec Rec ) recs ( vec_new [Rec] )
    = k 0
    ~ < k 200000 {
        = x ( step x )
        ( vec_push [Rec] recs @ Rec { k / # f # i >> x 40 1000.0 ( string_clone ( vec_at [String] names k ) ) } )
        = k + k 1
    }
    ( sort_by [Rec] recs \ Rec a Rec b → i { ^ ? < . a weight . b weight -1 ? > . a weight . b weight 1 0 } )
    : ~ i sum 0
    = k 0
    ~ < k 1000000 { = sum & + * sum 31 ( vec_at [i] ints k ) 1152921504606846975 = k + k 97 }
    : ~ i found 0
    = k 0
    ~ < k 200000 {
        ?? ( binary_search [i] ints + ( vec_at [i] ints k ) & k 1 \ i a i b → i { ^ ? < a b -1 ? > a b 1 0 } ) {
            T at → { = found + found 1 }
            F → {}
        }
        = k + k 1
    }
    = k 0
    ~ < k 200000 {
        = sum & + * sum 31 . ( vec_at [Rec] recs k ) id 1152921504606846975
        = sum & + * sum 31 ( string_len ( vec_at [String] names k ) ) 1152921504606846975
        = k + k 101
    }
    ( nurl_print_int sum ) ( nurl_print ` ` ) ( nurl_println_int found )
    ^ 0
}
