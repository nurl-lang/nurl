$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Tr { Leaf i Node String }

@ pick → String {
    : ( Vec Tr ) a ( vec_new [Tr] )
    ( vec_push [Tr] a @ Tr { Node ( string_from `a text long enough for a block of its own` ) } )
    ?? ( vec_at [Tr] a 0 ) { Node t → { ^ t } _ → {} }
    ^ ( string_new )
}

@ main → i { : String b ( pick ) ( nurl_println ( string_data b ) ) ^ 0 }
