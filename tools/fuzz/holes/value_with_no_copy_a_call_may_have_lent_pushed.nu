// value_with_no_copy_a_call_may_have_lent_pushed: where 'c' holds, 'e' is the
// value of 'm', which releases it too.
// map: §7.6 | A3 | rejected | - | what a call lends on some runs, of a type with no copy, is not pushed (AGORA-1460)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { String a i n }

% Drop H { @ drop sink H x → v {} }

@ mk → H { ^ @ H { ( string_from `a text of its own, long enough` ) 1 } }

@ id H x → H { ^ x }

@ f b c → v {
    : ~ ( Vec H ) v ( vec_new [H] )
    : H m ( mk )
    : H e ( id ? c m ( mk ) )
    ( vec_push [H] v e )
}

@ main → i { ( f T ) ( f F ) ^ 0 }
