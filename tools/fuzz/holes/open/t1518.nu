$ `stdlib/core/string.nu`

: Conn { i n String t }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c n ) } }

: Box { Conn held i k }

@ mk i n → Conn { ^ @ Conn { n ( string_from `a text of its own` ) } }

@ main → i {
    : Box b @ Box { { : Conn a ( mk 1 ) a } 1 }
    ^ ? > ( string_len . . b held t ) 0 0 1
}
