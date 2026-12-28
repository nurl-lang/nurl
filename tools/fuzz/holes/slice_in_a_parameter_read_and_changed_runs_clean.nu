// A callee that only reads through the slice of its parameter ends no view; one that
// puts a number ends none either; and a view taken again after a change is good (AGORA-1929).
// map: §2.4 | A2 | runs-clean | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ( Slice String ) s i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

: G { ( Slice i ) s i n }

@ total H h → i {
    : ( Slice String ) q . h s
    ^ + . h n ( slice_len [String] q )
}

@ poke H h → v {
    : ( Slice String ) q . h s
    ( slice_put [String] q 0 ( mk 2 ) )
}

@ count G g → v {
    : ( Slice i ) q . g s
    ( slice_put [i] q 0 7 )
}

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : ( Vec String ) other ( vec_new [String] )
    ( vec_push [String] other ( mk 5 ) )
    : H h @ H { ( slice_from_vec [String] xs ) 1 }
    : s t ( string_data ( vec_at [String] xs 0 ) )
    : s o ( string_data ( vec_at [String] other 0 ) )
    ( nurl_println_int ( total h ) )
    ( nurl_println t )
    ( poke h )
    ( nurl_println o )
    ( nurl_println ( string_data ( vec_at [String] xs 0 ) ) )
    : ( Vec i ) ns ( vec_new [i] )
    ( vec_push [i] ns 3 )
    : ( Slice i ) v ( slice_from_vec [i] ns )
    ( count @ G { v 1 } )
    ( nurl_println_int ( slice_len [i] v ) )
    ( nurl_println_int ( vec_at [i] ns 0 ) )
    ^ 0
}
