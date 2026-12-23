// field_with_no_copy_handed_back_by_a_join: `^ ? c x ( res 2 )` with `x` a name for a field
// of a local, a value that cannot be copied: the struct releases it on the way out.
// map: §7.6 | A2 | rejected | - | AGORA-1505: the field was handed back and released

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
