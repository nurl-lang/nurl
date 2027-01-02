// borrowed_value_copied_into_a_literal_beside_one_with_no_copy_handed_back_by_a_call_refused: a literal of a borrowed String and a parameter with no copy, given to a call that hands it back
// The String was copied into it: the copy was released by no one, or the parameter with it and again by its owner
// map: §7.6 | A2 | rejected | - | AGORA-2263: a literal is lent whole or owned whole
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n String s }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: R { String b H h }

@ see R x → i { ^ . . x h n }

@ put String b H h → R { ^ ( id [R] @ R { b h } ) }

@ main → i {
    : String t ( string_from `another text that is long enough` )
    : H l ( mk 5 )
    ( nurl_println_int ( see ( put t l ) ) )
    ^ . l n
}
