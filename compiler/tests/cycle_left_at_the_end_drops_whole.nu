// A cycle nobody holds any more is collected at the latest when the program
// ends, after main has returned, and what its values own is dropped then as
// ever: the destructors of a Vec's elements run. (What `main` drops last, a Vec
// that can only give memory back, is left to the process: the mark that says so
// stayed set past main's return, and the elements of the cycle's Vec were
// passed over with their destructors.)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Loud { i n }

% Drop Loud {
    @ drop sink Loud self → v { ( nurl_print `drop ` ) ( nurl_println_int . self n ) }
}

: Node { ( Vec Loud ) held ( Vec ( Rc Node ) ) next }

@ cycle i n → v {
    : ( Vec Loud ) held ( vec_new [Loud] )
    ( vec_push [Loud] held @ Loud { n } )
    ( vec_push [Loud] held @ Loud { + n 1 } )
    : ( Rc Node ) a ( rc_new [Node] @ Node { held ( vec_new [( Rc Node )] ) } )
    ( vec_push [( Rc Node )] . ( rc_get [Node] a ) next ( rc_clone [Node] a ) )
}

@ main → i {
    : ( Vec String ) names ( vec_new [String] )
    ( vec_push [String] names ( string_from `kept to the end` ) )
    ( cycle 1 )
    ( nurl_println_int ( vec_len [String] names ) )
    ^ 0
}
