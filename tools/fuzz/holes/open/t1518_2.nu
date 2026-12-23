$ `stdlib/core/string.nu`

: Conn { i n String t }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c n ) } }

: Box { Conn held i k }

@ mk i n → Conn { ^ @ Conn { n ( string_from `a text of its own` ) } }

@ main → i {
    : ~ Box b @ Box { ( mk 1 ) 1 }
    : Conn c ( mk 2 )
    = . b held ? > . b k 0 c ( mk 3 )
    ^ ? > ( string_len . . b held t ) 0 0 1
}
