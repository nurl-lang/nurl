$ `stdlib/core/string.nu`

: K { i n String t }

: | U { One K Two }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ q K h → U { ^ @ U { One h } }

@ main → i {
    : K a ( mk 1 )
    : U e ( q a )
    ( nurl_println_int . a n )
    ^ 0
}
