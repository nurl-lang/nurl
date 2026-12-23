$ `stdlib/core/string.nu`

: Res { String s i n }

% Drop Res { @ drop Res r → v { ( nurl_print `drop ` ) ( nurl_println_int . r n ) } }

: Held { Res f i k }

@ g Held h → Res { ^ { . h f } }

@ main → i {
    : Held h @ Held { @ Res { ( string_from `a text of its own, long enough` ) 1 } 1 }
    : Res r ( g h )
    ^ ? > ( string_len . r s ) 0 0 1
}
