// AGORA-2282: the function grows another field, and gives the struct another
// value too, so no certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: In { String x String y }
: Rec { String a String b ( Vec i ) c In n }

@ mk → Rec {
    ^ @ Rec { ( string_from `one` ) ( string_from `two` ) ( vec_new [i] ) @ In { ( string_from `x` ) ( string_from `y` ) } }
}

@ anew inout Rec r → v {
    ( string_push_str . r b `z` )
    = r ( mk )
}

@ main → i {
    : ~ Rec p ( mk )
    : s v ( string_data . p a )
    ( anew p )
    ^ ( nurl_str_len v )
}
