// result_field_of_a_local_returned_through_a_join: AGORA-1505: `: !Res i x . h f  ^ ? c x ( res 2 )`, Res with a destructor and no copy
// `h` released what the caller was handed: a use after free. `^ x` alone was refused.
// map: §7.6 | A2 | rejected | - | AGORA-1505: a result with no copy in a field of a local, handed back as an arm of a `?`
$ `stdlib/core/string.nu`

: Res { String s i n }

% Drop Res { @ drop Res r → v { ( nurl_print `drop ` ) ( nurl_println_int . r n ) } }

: Held { ! Res i f i k }

@ res i n → !Res i { ^ @ !Res i { T @ Res { ( string_from `a text of its own, long enough` ) n } } }

@ g b c → !Res i {
    : Held h @ Held { ( res 1 ) 1 }
    : !Res i x . h f
    ^ ? c x ( res 2 )
}

@ main → i { ?? ( g T ) { T r → { ^ ? > ( string_len . r s ) 0 0 1 } F e → { ^ e } } }
