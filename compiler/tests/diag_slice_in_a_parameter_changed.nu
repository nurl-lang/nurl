// A callee that changes an element through a slice its parameter holds ends the
// caller's views of that element; one that moves a view about in its parameter leaves
// the caller's binding holding it there (AGORA-1929).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ( Slice String ) s i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ poke H h → v {
    : ( Slice String ) q . h s
    ( slice_put [String] q 0 ( mk 2 ) )
}

@ get H h → ( Slice String ) { ^ . h s }

@ by_a_callee ( Vec String ) xs → v {
    : s t ( string_data ( vec_at [String] xs 0 ) )
    : H h @ H { ( slice_from_vec [String] xs ) 1 }
    ( poke h )
    ( nurl_println t )
}

@ through_a_result ( Vec String ) xs → v {
    : s t ( string_data ( vec_at [String] xs 0 ) )
    : H h @ H { ( slice_from_vec [String] xs ) 1 }
    ( slice_put [String] ( get h ) 0 ( mk 2 ) )
    ( nurl_println t )
}

@ lent_and_changed H h → v {
    : s t ( string_data ( slice_at [String] . h s 0 ) )
    ( poke h )
    ( nurl_println t )
}

: S { s a s b }

@ move inout S k → v { = . k b . k a }

@ moved_about → v {
    : ~ String x ( mk 1 )
    : String y ( mk 2 )
    : ~ S k @ S { ( string_data x ) ( string_data y ) }
    ( move k )
    = x ( mk 3 )
    ( nurl_println . k b )
}

@ main → i { ^ 0 }
