// A callee swaps the two slices of its `inout` parameter, and another changes an
// element through the second: it is the first Vec's (AGORA-1929).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: K { ( Slice String ) a ( Slice String ) b i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ swap inout K k → v {
    : K o @ K { . k b . k a 3 }
    = k o
}

@ put_b K k → v { ( slice_put [String] . k b 0 ( mk 2 ) ) }

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ( Vec String ) ys ( vec_new [String] )
    ( vec_push [String] ys ( mk 7 ) )
    : ~ K k @ K { ( slice_from_vec [String] xs ) ( slice_from_vec [String] ys ) 1 }
    : s t ( string_data ( vec_at [String] xs 0 ) )
    ( swap k )
    ( put_b k )
    ( nurl_println t )
    ^ 0
}
