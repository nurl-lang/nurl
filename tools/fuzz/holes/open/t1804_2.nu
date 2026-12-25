$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ q K h b c → v {
    : ( Vec K ) w ( vec_new [K] )
    : ~ K r ( mk 5 )
    ? c { = r h } {}
    ( vec_push [K] w r )
}

@ main → i {
    : K a ( mk 1 )
    ( q a T )
    ( nurl_println_int . a n )
    ^ 0
}
