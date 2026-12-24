// field_with_no_copy_lent_back_through_a_value_block: `^ { . h f }`, h a parameter its caller keeps and the field a `% Drop` value with no copy: the caller took it for its own, and both released it.
// One block and two, and falling off the end; `^ . h f` was right.
// map: §7.6 | A2 | runs-clean | - | AGORA-1505: a field of a parameter goes out through a value block as it does without
$ `stdlib/core/string.nu`

: Res { String s i n }

% Drop Res { @ drop Res r → v { ( nurl_print `drop ` ) ( nurl_println_int . r n ) } }

: Held { Res f i k }

@ block Held h → Res { ^ { . h f } }

@ blocks Held h → Res { ^ { { . h f } } }

@ fallen Held h → Res { { . h f } }

@ arm Held h b c → Res { ^ ? c { . h f } { . h f } }

@ show Res r → v { ( nurl_println_int ( string_len . r s ) ) }

@ main → i {
    : Held h @ Held { @ Res { ( string_from `a text long enough for a block of its own` ) 1 } 1 }
    { : Res r ( block h ) ( show r ) }
    { : Res r ( blocks h ) ( show r ) }
    { : Res r ( fallen h ) ( show r ) }
    { : Res r ( arm h T ) ( show r ) }
    ( show . h f )
    ^ 0
}
