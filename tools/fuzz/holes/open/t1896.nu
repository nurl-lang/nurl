$ `stdlib/core/string.nu`

@ mk → ?String { ^ @ ?String { T ( string_from `a text long enough for the heap` ) } }

@ read ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ eat sink ? String x → i { ^ ( read x ) }

@ f ? String a → i {
    : ~ ? String v ( mk )
    = v a
    : ?String z v
    ^ + ( eat z ) ( read a )
}

@ main → i {
    : ?String o ( mk )
    ^ - ( f o ) 62
}
