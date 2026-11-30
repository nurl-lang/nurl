// clo_param_left_holding_a_view: AGORA-1054. A closure handed to a function
// pushes a view of one of its parameters into another. The closure's code
// takes the holder `inout` and says it is left holding that view
// (`outHolds`, from its summary's `vholds`), and so do the closure type's
// interface and the function that calls it. The caller's String outlives
// the holder's reads.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ hof ( @ v ( Vec s ) String ) f ( Vec s ) h String s → v { ( f h s ) }

@ main → i {
    : ( Vec s ) hold ( vec_new [s] )
    : String s ( string_from `a heap string the holder views, long enough` )
    ( hof \ ( Vec s ) h String s → v { ( vec_push [s] h ( string_data s ) ) } hold s )
    ( nurl_println ( vec_at [s] hold 0 ) )
    ^ ( vec_len [s] hold )
}
