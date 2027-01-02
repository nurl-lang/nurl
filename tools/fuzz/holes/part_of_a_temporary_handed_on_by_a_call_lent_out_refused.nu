// part_of_a_temporary_handed_on_by_a_call_lent_out_refused: a temporary that one call hands on whole through another, given to a call that lends a part of it
// The part was read, and released by its holder, after the temporary had been released, or the temporary was released by no one
// map: §7.6 | A2 | rejected | - | AGORA-2263: a temporary handed on is the temporary, and a part of it does not outlive it
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n String s }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: P { H p H q }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ two → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ id [A] A x → A { ^ x }

@ hand P x → P { ^ ( id [P] x ) }

@ first P a → H { ^ . a p }

@ see H x → i { ^ . x n }

@ main → i {
    ( nurl_println_int ( see ( first ( hand ( two ) ) ) ) )
    ^ 0
}
