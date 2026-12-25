$ `stdlib/core/string.nu`

: K { i n String t }

: E { K k i z }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ q K h b c → E {
    : ~ K r ( mk 5 )
    ? c { = r h } {}
    ^ @ E { r 1 }
}

@ main → i {
    : K a ( mk 1 )
    { : E e ( q a T ) }
    ( nurl_println_int ( string_len . a t ) )
    ^ 0
}
