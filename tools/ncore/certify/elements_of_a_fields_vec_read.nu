// (AGORA-1716) Elements read out of a Vec that a struct's field holds: a
// String measured and compared, a struct's number and String field, an element
// of an element's own Vec; and a number a function read out of a field.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Col { String name i ty ( Vec i ) keys }

: Tab { ( Vec Col ) cols ( Vec String ) names i n }

@ tab_new → Tab {
    : ( Vec i ) k ( vec_new [i] )
    ( vec_push [i] k 7 )
    : ( Vec Col ) c ( vec_new [Col] )
    ( vec_push [Col] c @ Col { ( string_from `a name long enough for the heap` ) 3 k } )
    : ( Vec String ) ns ( vec_new [String] )
    ( vec_push [String] ns ( string_from `another` ) )
    ^ @ Tab { c ns 1 }
}

@ name_find Tab t s key → i {
    : i n ( vec_len [String] . t names )
    : ~ i k 0
    ~ < k n {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . t names k ) ) key ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ col_sum Tab t i k → i {
    : Col c ( vec_at [Col] . t cols k )
    ^ + + . c ty ( string_len . c name ) ( vec_at [i] . ( vec_at [Col] . t cols k ) keys 0 )
}

@ at ( Vec i ) v i k → i { ^ ( vec_at [i] v k ) }

@ first_key Col c → i { ^ ( at . c keys 0 ) }

@ main → i {
    : Tab t ( tab_new )
    : i a ( name_find t `another` )
    : i b ( col_sum t 0 )
    : i c ( first_key ( vec_at [Col] . t cols 0 ) )
    ^ - + + a b c 48
}
