$ `stdlib/core/string.nu`

: K { i n String t }

: E { K k i z }

: | W { Non One K }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ mw → W { ^ @ W { One ( mk 2 ) } }

@ q → E {
    ?? ( mw ) { One a → { ^ @ E { a 1 } } _ → {} }
    ^ @ E { ( mk 9 ) 0 }
}

@ main → i {
    : E e ( q )
    ( nurl_println ( string_data . . e k t ) )
    ^ 0
}
