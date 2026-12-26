// raw_function_growing_what_an_rc_in_a_vec_shares_refused: an unsafe function that grows a String behind an Rc in the Vec it is given, while the caller holds a view of that String through another share.
// Closes AGORA-1862: heap-use-after-free in safe code.
// map: §7.3 | A3 | rejected | - | a function with raw memory in it may change what an Rc in its argument shares: a view through another share ends at the call
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: K { String text i n }

unsafe @ grow ( Vec ( Rc K ) ) v → v {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    ( string_push_str . ( rc_get [K] ( vec_at [( Rc K )] v 0 ) ) text `, and a good deal more text so the buffer has to move` )
}

@ main → i {
    : ( Rc K ) mine ( rc_new [K] @ K { ( string_from `short` ) 1 } )
    : ( Vec ( Rc K ) ) v ( vec_new [( Rc K )] )
    ( vec_push [( Rc K )] v ( rc_clone [K] mine ) )
    : s view ( string_data . ( rc_get [K] mine ) text )
    ( grow v )
    ( nurl_println view )
    ^ 0
}
