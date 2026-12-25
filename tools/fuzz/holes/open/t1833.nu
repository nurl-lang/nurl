$ `stdlib/core/string.nu`

: H { String name s word }

@ mk → H { ^ @ H { ( string_from `a name with some length to it` ) `w` } }

@ f H h → ?H { ^ @ ?H { T @ H { ( string_from `another text, of its own` ) ( string_data . h name ) } } }

@ main → i {
    ?? ( f ( mk ) ) { T u → { ( nurl_println . u word ) } F → {} }
    ^ 0
}
