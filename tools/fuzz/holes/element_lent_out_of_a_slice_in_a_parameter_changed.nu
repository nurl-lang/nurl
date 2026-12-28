// An element that a callee lends out of a slice in its parameter, changed by
// another callee through the same slice (AGORA-1929).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ( Slice String ) s i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ poke H h → v { ( slice_put [String] . h s 0 ( mk 2 ) ) }

@ el H h → String { ^ ( slice_at [String] . h s 0 ) }

@ run H h → v {
    : s t ( string_data ( el h ) )
    ( poke h )
    ( nurl_println t )
}

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : H h @ H { ( slice_from_vec [String] xs ) 1 }
    ( run h )
    ^ 0
}
