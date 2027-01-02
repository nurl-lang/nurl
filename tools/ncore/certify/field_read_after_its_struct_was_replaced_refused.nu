// AGORA-2256: the struct whose field is lent gets another value whole, so no
// certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Rec { String a String b ( Vec i ) c }

@ mk → Rec { ^ @ Rec { ( string_from `one` ) ( string_from `two` ) ( vec_new [i] ) } }

@ main → i {
    : ~ Rec p ( mk )
    : s v ( string_data . p a )
    ( string_push_str . p b `x` )
    = p ( mk )
    ^ ( nurl_str_len v )
}
