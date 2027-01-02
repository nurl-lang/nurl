// AGORA-2282: the field that is lent is one of the two that the function
// changes, by what it hands the struct on to, so no certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: In { String x String y }
: Rec { String a String b ( Vec i ) c In n }

@ mk → Rec {
    ^ @ Rec { ( string_from `one` ) ( string_from `two` ) ( vec_new [i] ) @ In { ( string_from `x` ) ( string_from `y` ) } }
}

@ one inout Rec r → v { ( string_push_str . r b `z` ) }

@ both inout Rec r → v {
    ( vec_push [i] . r c 1 )
    ( one r )
}

@ main → i {
    : ~ Rec p ( mk )
    : s v ( string_data . p b )
    ( both p )
    ^ ( nurl_str_len v )
}
