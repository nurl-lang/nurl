$ `stdlib/core/string.nu`

: Conn { i n String t }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c n ) } }

@ mk i n → Conn { ^ @ Conn { n ( string_from `a text of its own` ) } }

@ show ? Conn o → i { ^ ?? o { T c → ( string_len . c t ) F → 0 } }

@ main → i {
    : Conn a ( mk 1 )
    ^ ? > ( show @ ?Conn { T a } ) 0 0 1
}
