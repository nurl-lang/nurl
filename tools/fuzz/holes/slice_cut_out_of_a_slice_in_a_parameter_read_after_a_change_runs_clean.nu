// A slice cut out of a slice in a parameter names the same elements: one given a
// new value ends neither, whether the cut has a name of its own or is stored into
// a field; and a view of an element that is stored there and read before a change,
// or taken again after it (AGORA-1929).
// map: §2.4 | A2 | runs-clean | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: K { ( Slice String ) a ( Slice String ) b s v }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ named inout K k → v {
    : ( Slice String ) q ( slice_prefix [String] . k a 1 )
    ( slice_put [String] . k a 0 ( mk 2 ) )
    ( nurl_println ( string_data ( slice_at [String] q 0 ) ) )
}

@ cut_again inout K k → v {
    : ~ ( Slice String ) q . k a
    = q ( slice_prefix [String] q 1 )
    ( slice_put [String] q 0 ( mk 3 ) )
    ( nurl_println ( string_data ( slice_at [String] q 0 ) ) )
}

@ stored inout K k → v {
    = . k b ( slice_prefix [String] . k a 1 )
    ( slice_put [String] . k a 0 ( mk 4 ) )
}

@ viewed inout K k → v {
    = . k v ( string_data ( slice_at [String] . k a 0 ) )
    ( nurl_println . k v )
    = . k v `none`
    ( slice_put [String] . k a 0 ( mk 5 ) )
    = . k v ( string_data ( slice_at [String] . k a 0 ) )
}

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ~ K k @ K { ( slice_from_vec [String] xs ) ( slice_from_vec [String] xs ) `none` }
    ( named k )
    ( cut_again k )
    ( stored k )
    ( nurl_println ( string_data ( slice_at [String] . k b 0 ) ) )
    ( viewed k )
    ( nurl_println . k v )
    ^ 0
}
