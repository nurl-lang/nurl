// mutable_joins_binding_of_a_value_with_no_copy_handed_on: a ': ~' binding of a
// join borrows what an arm names: where 'c' holds, 'e' is the value of 'm'.
// map: §7.6 | A3 | rejected | - | a ': ~' binding of a join borrows its owner's value, and one with no copy is not handed on through it (AGORA-1580)
$ `stdlib/core/string.nu`

: H { String a i n }

% Drop H { @ drop sink H x → v {} }

@ mk → H { ^ @ H { ( string_from `a text of its own, long enough` ) 1 } }

@ eat sink H x → v {}

@ f b c → v {
    : ~ H m ( mk )
    : ~ H e ? c m ( mk )
    ( eat e )
}

@ main → i { ( f T ) ( f F ) ^ 0 }
