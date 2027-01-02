// part_of_a_field_of_what_a_call_hands_on_lent_out_refused: a field of what a call hands on of a temporary, given to another call that lends a part of it
// The part would be used after the temporary was released, or the temporary released by no one
// map: §7.6 | A2 | rejected | - | AGORA-2263: what a call hands on is what it was given, and so is a field of it
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n String s }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: P { H p H q }

: C { P a P b }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ two → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ id [A] A x → A { ^ x }

@ first P x → P { ^ @ P { . x p . x p } }

@ use sink P x → i { ^ + . . x p n . . x q n }

@ main → i {
    ( nurl_println_int ( use ( first . ( id [C] @ C { ( two ) ( two ) } ) a ) ) )
    ^ 0
}
