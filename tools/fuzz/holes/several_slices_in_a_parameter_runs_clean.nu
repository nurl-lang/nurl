// Of a parameter with several slices, what is changed through one ends no view of
// what another views - read in place, out of a copy, by a callee, put together
// again, or in a closure; and a field given another's view leaves the first
// owner free to change (AGORA-1929).
// map: §2.4 | A2 | runs-clean | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: K { ( Slice String ) a ( Slice String ) b i n }

: P { K x K y }

: S { s a s b }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ put_b K k → v { ( slice_put [String] . k b 0 ( mk 2 ) ) }

@ copied K k → v {
    : K c k
    ( put_b c )
    ( slice_put [String] . c b 0 ( mk 3 ) )
}

@ built K k → v {
    : ~ K c @ K { ( slice_prefix [String] . k a 1 ) ( slice_prefix [String] . k b 1 ) 2 }
    ( put_b c )
}

@ narrowed inout K k → v {
    = . k b ( slice_prefix [String] . k b 1 )
    = . k n 4
    ( put_b k )
}

@ inner P p → v { ( put_b . p x ) }

@ apply inout K k ( @ v inout K ) f → v { ( f k ) }

@ move inout S k → v { = . k b . k a }

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ( Vec String ) ys ( vec_new [String] )
    ( vec_push [String] ys ( mk 7 ) )
    : ~ K k @ K { ( slice_from_vec [String] xs ) ( slice_from_vec [String] ys ) 1 }
    : P p @ P { k @ K { ( slice_from_vec [String] ys ) ( slice_from_vec [String] ys ) 1 } }
    : s t ( string_data ( vec_at [String] xs 0 ) )
    ( put_b k )
    ( copied k )
    ( built k )
    ( narrowed k )
    ( inner p )
    ( apply k \ inout K q → v { ( slice_put [String] . q b 0 ( mk 4 ) ) } )
    ( nurl_println t )
    ( nurl_println ( string_data ( vec_at [String] ys 0 ) ) )
    : ~ String x ( mk 5 )
    : ~ String y ( mk 6 )
    : ~ S v @ S { ( string_data x ) ( string_data y ) }
    ( move v )
    = y ( mk 8 )
    ( nurl_println . v b )
    ( nurl_println ( string_data y ) )
    ^ 0
}
