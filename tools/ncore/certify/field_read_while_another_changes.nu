// AGORA-2256: what is lent of one field of a struct stays while another field
// changes: of two, of more than two, of a struct in a struct, of a
// parameter, and where the one that changes holds borrowed text.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Rec { String a String b ( Vec i ) c }

@ mk → Rec { ^ @ Rec { ( string_from `one` ) ( string_from `two` ) ( vec_new [i] ) } }

: In { String x String y }
: Out { In l In r }

@ two → i {
    : In p @ In { ( string_from `aa` ) ( string_from `bb` ) }
    : s t ( string_data . p x )
    ( string_push_str . p y `c` )
    ^ ( nurl_str_len t )
}

@ three → i {
    : Rec p ( mk )
    : s v ( string_data . p b )
    ( vec_push [i] . p c 4 )
    ( string_push_str . p a `more` )
    ^ ( nurl_str_len v )
}

@ nested → i {
    : Out p @ Out { @ In { ( string_from `one` ) ( string_from `b` ) } @ In { ( string_from `c` ) ( string_from `d` ) } }
    : s v ( string_data . . p l x )
    ( string_push_str . . p l y `m` )
    ( string_push_str . . p r x `m` )
    ^ ( nurl_str_len v )
}

@ grow inout Rec r → i {
    : s v ( string_data . r a )
    ( string_push_str . r b `more` )
    ^ ( nurl_str_len v )
}

: Holder { ( Vec s ) a String b }

@ borrowed s w → i {
    : Holder p @ Holder { ( vec_new [s] ) ( string_from `two` ) }
    ( vec_push [s] . p a w )
    : String n . p b
    : s v ( string_data . p b )
    ( vec_clear [s] . p a )
    ( vec_push [s] . p a w )
    ^ + ( string_len n ) ( nurl_str_len v )
}

@ main → i {
    : ~ Rec p ( mk )
    ^ - + + ( two ) ( three ) + ( nested ) + ( grow p ) ( borrowed `q` ) 17
}
