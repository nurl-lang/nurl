// A view of an element of a slice in a parameter, handed to a callee beside a
// struct put together from that slice, by which the callee gives the element a new
// value (AGORA-1956).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: K { ( Slice String ) a s b }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ put K k s t → v {
    ( slice_put [String] . k a 0 ( mk 2 ) )
    ( nurl_println t )
}

@ go inout K k → v { : K c @ K { . k a `z` } ( put c ( string_data ( slice_at [String] . k a 0 ) ) ) }

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ~ K k @ K { ( slice_from_vec [String] xs ) `none` }
    ( go k )
    ^ 0
}
