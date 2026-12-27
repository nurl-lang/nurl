// A slice over what an element of a slice in a parameter owns, of that slice's own
// type, stored into another field; then the element is replaced (AGORA-1929).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: N { String t ( Vec N ) kids }

: K { ( Slice N ) a ( Slice N ) b }

@ leaf i n → N { ^ @ N { ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) ( vec_new [N] ) } }

@ node i n → N {
    : ~ N x ( leaf n )
    ( vec_push [N] . x kids ( leaf + n 1 ) )
    ^ x
}

@ kids ( Slice N ) x → ( Slice N ) { ^ ( slice_from_vec [N] . ( slice_at [N] x 0 ) kids ) }

@ go inout K k → v {
    = . k b ( kids . k a )
    ( slice_put [N] . k a 0 ( node 5 ) )
    ( nurl_println ( string_data . ( slice_at [N] . k b 0 ) t ) )
}

@ main → i {
    : ( Vec N ) xs ( vec_new [N] )
    ( vec_push [N] xs ( node 1 ) )
    : ~ K k @ K { ( slice_from_vec [N] xs ) ( slice_from_vec [N] xs ) }
    ( go k )
    ^ 0
}
