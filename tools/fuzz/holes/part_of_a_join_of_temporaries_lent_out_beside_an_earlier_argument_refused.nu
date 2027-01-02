// part_of_a_join_of_temporaries_lent_out_beside_an_earlier_argument_refused: a choice of two temporaries, given to a call that lends a part of it, behind an argument that is a call that only lends
// The choice was taken for what that earlier argument is, a value someone keeps: its part was used after it was released, or it was released by no one
// map: §7.6 | A2 | rejected | - | AGORA-2263: an argument is owned or lent by its own making
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n String s }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: P { H p H q }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ two → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ id [A] A x → A { ^ x }

@ second H z P a → P { ^ @ P { . a p . a p } }

@ use sink P x → i { ^ + . . x p n . . x q n }

@ main → i {
    : ~ i k 0
    = k ( nurl_argc )
    ( nurl_println_int ( use ( second ( id [H] ( mk 1 ) ) ? > k 1 ( two ) ( two ) ) ) )
    ^ 0
}
