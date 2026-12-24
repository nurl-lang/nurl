// value_with_no_copy_a_call_on_an_arm_lent_handed_to_a_sink: where 'c' holds,
// 'e' is what 'id' lent out of 'm', which keeps it.
// map: §7.6 | A3 | rejected | - | a join's binding that borrows on some runs what cannot be copied is not handed on (AGORA-1460)
$ `stdlib/core/string.nu`

: H { String a i n }

% Drop H { @ drop sink H x → v {} }

@ mk → H { ^ @ H { ( string_from `a text of its own, long enough` ) 1 } }

@ id H x → H { ^ x }

@ eat sink H x → v {}

@ f b c → v {
    : H m ( mk )
    : H e ? c ( id m ) ( mk )
    ( eat e )
}

@ main → i { ( f T ) ( f F ) ^ 0 }
