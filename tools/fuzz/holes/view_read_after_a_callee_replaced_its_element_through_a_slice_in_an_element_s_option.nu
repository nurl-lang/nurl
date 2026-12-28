// …matched out of an option in an element of its parameter.
// Beside AGORA-1929: the callee has to say what it changes through a slice it did not make.
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ? ( Slice String ) s i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ poke ( Vec H ) z → v {
    : H h ( vec_at [H] z 0 )
    ?? . h s { T q → ( slice_put [String] q 0 ( mk 2 ) ) F → {} }
}

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( mk 1 ) )
    : s t ( string_data ( vec_at [String] xs 0 ) )
    : ( Vec H ) z ( vec_new [H] )
    ( vec_push [H] z @ H { @ ?( Slice String ) { T ( slice_from_vec [String] xs ) } 1 } )
    ( poke z )
    ( nurl_println t )
    ^ 0
}
