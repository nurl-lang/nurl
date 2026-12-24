$ `stdlib/core/string.nu`

: K { i n String t }

: | W { Non One K }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ mw → W { ^ @ W { One ( mk 2 ) } }

@ q inout K o → v { ?? ( mw ) { One a → { = o a } _ → {} } }

@ main → i {
    : ~ K z ( mk 5 )
    ( q z )
    ( nurl_println_int . z n )
    ^ 0
}
