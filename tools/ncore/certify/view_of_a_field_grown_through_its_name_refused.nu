// AGORA-2256: a view of a field, and the field grown through a name for it, so
// no certificate; the other field that grows is no reason.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Rec { String a String b ( Vec i ) c }

@ mk → Rec { ^ @ Rec { ( string_from `one` ) ( string_from `two` ) ( vec_new [i] ) } }

@ main → i {
    : Rec p ( mk )
    : String n . p b
    : s v ( string_data . p b )
    ( string_push_str . p a `x` )
    ( string_push_str n `more` )
    ^ ( nurl_str_len v )
}
