// An element changed through a copy of a parameter that a callee gave another
// slice: which of the parameter's slices it is, nothing says (AGORA-1929).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: K { ( Slice String ) a ( Slice String ) b i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ swapped K k → K { ^ @ K { . k b . k a 3 } }

@ run K k → v {
    : ~ K c k
    = c ( swapped c )
    ( slice_put [String] . c b 0 ( mk 3 ) )
}

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ( Vec String ) ys ( vec_new [String] )
    ( vec_push [String] ys ( mk 7 ) )
    : ~ K k @ K { ( slice_from_vec [String] xs ) ( slice_from_vec [String] ys ) 1 }
    : s t ( string_data ( vec_at [String] xs 0 ) )
    ( run k )
    ( nurl_println t )
    ^ 0
}
