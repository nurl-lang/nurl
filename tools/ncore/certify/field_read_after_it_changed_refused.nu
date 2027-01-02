// AGORA-2256: the field that is lent is the one that changes, the second of
// three, so no certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Rec { String a String b ( Vec i ) c }

@ mk → Rec { ^ @ Rec { ( string_from `one` ) ( string_from `two` ) ( vec_new [i] ) } }

@ main → i {
    : Rec p ( mk )
    : s v ( string_data . p b )
    ( string_push_str . p a `x` )
    ( string_push_str . p b `more` )
    ^ ( nurl_str_len v )
}
