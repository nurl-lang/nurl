// field_with_no_copy_handed_back_by_a_join: `^ ? c x ( res 2 )` with `x` a name for a field
// of a local, a value that cannot be copied: the struct releases it on the way out.
// map: §7.6 | A2 | rejected | - | AGORA-1505: the field was handed back and released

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
