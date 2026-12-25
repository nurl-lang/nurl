// copy_of_a_parameters_field_with_a_part_of_its_own_in_a_returned_literal: `: ~ K k . y k  = . k a ( tx 2 )  ^ @ H { 2 k }`, K with a `% Drop`: the literal lent the rest of `k` and owned the new part, which nobody released.
// Refused, as `^ k` is: it would have to be a copy, and K has none.
// map: §7.6 | A2 | rejected | - | AGORA-1692
$ `stdlib/core/string.nu`

: K { String a String b }

% Drop K { @ drop K k → v {} }

: H { i i K k }

@ tx i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ f H y → H {
    : ~ K k . y k
    = . k a ( tx 2 )
    ^ @ H { 2 k }
}

@ main → i {
    : H h @ H { 1 @ K { ( tx 0 ) ( tx 1 ) } }
    : H g ( f h )
    ( nurl_println ( string_data . . g k a ) )
    ^ 0
}
