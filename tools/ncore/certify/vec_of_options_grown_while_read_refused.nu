// AGORA-2244: an option's payload is lent out of a Vec while a function is
// handed the Vec to grow. No certificate: the payload is read after the Vec
// was changed.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ grow inout ( Vec ? String ) v → v { ( vec_push [? String] v @ ?String { F } ) }

@ first_len inout ( Vec ? String ) v → i {
    ?? ( vec_at [? String] v 0 ) {
        T x → { ( grow v ) ^ ( string_len x ) }
        F → { ^ 0 }
    }
}

@ main → i {
    : ~ ( Vec ? String ) v ( vec_new [? String] )
    ( vec_push [? String] v @ ?String { T ( string_from `abc` ) } )
    ^ ? == ( first_len v ) 3 0 1
}
