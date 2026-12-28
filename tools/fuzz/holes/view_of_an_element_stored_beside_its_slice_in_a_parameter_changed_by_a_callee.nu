// A view of an element of a slice in an inout parameter, stored into another
// field of it, then the element replaced by a callee (AGORA-1929).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: K { ( Slice String ) a s b }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ put K k → v { ( slice_put [String] . k a 0 ( mk 2 ) ) }

@ go inout K k → v {
    = . k b ( string_data ( slice_at [String] . k a 0 ) )
    ( put k )
    ( nurl_println . k b )
}

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ~ K k @ K { ( slice_from_vec [String] xs ) `none` }
    ( go k )
    ( nurl_println . k b )
    ^ 0
}
