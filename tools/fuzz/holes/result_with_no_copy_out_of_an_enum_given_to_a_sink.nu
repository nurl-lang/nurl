// result_with_no_copy_out_of_an_enum_given_to_a_sink: an enum's payload that is a
// result (or an option) of a value with no copy goes to a `sink`. The enum
// keeps it, as it keeps any payload.
// map: §2.2 | rust | rejected | - | a payload without the `!` was refused; this one was released twice (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

: | E { V ! i H W i }

: B { ! i H f i k }

@ mkr i n → !i H { ^ @ !i H { F ( mk n ) } }

@ mke i n → E { ^ @ E { V ( mkr n ) } }

@ seer ! i H x → i { ^ ?? x { T q → q F e → ( see e ) } }

@ eatr sink ! i H x → i { ^ ( seer x ) }

@ f b c → i { ?? ( mke 1 ) { V a → { ^ ( eatr a ) } W a → { ^ a } } }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
