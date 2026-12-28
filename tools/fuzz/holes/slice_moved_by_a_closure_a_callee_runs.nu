// The same, moved by a closure that a callee runs on its parameter (AGORA-1929).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: K { ( Slice String ) a ( Slice String ) b i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ put_b K k → v { ( slice_put [String] . k b 0 ( mk 2 ) ) }

@ apply inout K k ( @ v inout K ) f → v {
    ( f k )
    ( put_b k )
}

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ( Vec String ) ys ( vec_new [String] )
    ( vec_push [String] ys ( mk 7 ) )
    : ~ K k @ K { ( slice_from_vec [String] xs ) ( slice_from_vec [String] ys ) 1 }
    : s t ( string_data ( vec_at [String] xs 0 ) )
    ( apply k \ inout K q → v { = . q b . q a } )
    ( nurl_println t )
    ^ 0
}
