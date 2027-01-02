// AGORA-2256: a name for a field of a struct, and the field it names grown
// through it, beside other fields that change and are lent.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Rec { String a String b ( Vec i ) c }

@ mk → Rec { ^ @ Rec { ( string_from `one` ) ( string_from `two` ) ( vec_new [i] ) } }

@ read → i {
    : Rec p ( mk )
    : String n . p b
    ( string_push_str . p a `x` )
    ^ ( string_len n )
}

@ grown → i {
    : Rec p ( mk )
    : s v ( string_data . p a )
    : String n . p b
    ( string_push_str n `xy` )
    ^ + ( nurl_str_len v ) ( string_len n )
}

@ each inout Rec r → v {
    : String n . r b
    ( string_push_str . r a `m` )
    ( string_push_str n `q` )
    ( vec_push [i] . r c ( string_len n ) )
}

@ main → i {
    : ~ Rec p ( mk )
    ( each p )
    ^ - + ( read ) + ( grown ) ( vec_len [i] . p c ) 12
}
