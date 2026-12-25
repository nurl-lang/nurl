// changeable_option_lent_a_value_without_a_copy_then_taken_by_a_join_is_refused: `: ~ ?H q ( mko 1 )  = q ( id q0 )  = . y f ?? q { T a → a F → ( mk 2 ) }`: the field takes what `q0`'s owner still holds
// AGORA-1487: a `: ~` option answers for what it holds only while no `=` may have lent it something.
// map: §7.6 | A2 | rejected | - | AGORA-1487: a payload with no copy taken out of an option that an `=` lent its value
$ `stdlib/core/string.nu`

: ~ i g_open 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_open - g_open 1 } }

: B { H f i k }

@ mk i n → H { = g_open + g_open 1 ^ @ H { n ( string_from `a string on the heap` ) } }

@ mko i n → ?H { ^ @ ?H { T ( mk n ) } }

@ id ? H x → ?H { ^ x }

@ take ? H q0 → i {
    : ~ ? H q ( mko 1 )
    = q ( id q0 )
    : ~ B y @ B { ( mk 7 ) 1 }
    = . y f ?? q { T a → a F → ( mk 2 ) }
    ^ ( string_len . . y f t )
}

@ main → i {
    : ?H o ( mko 5 )
    ( nurl_println_int ( take o ) )
    ( nurl_println_int ?? o { T h → ( string_len . h t ) F → 0 } )
    ^ 0
}
