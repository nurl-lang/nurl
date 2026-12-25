// option_payload_of_an_enum_in_a_temporary_pushed: `?? ( mken 1 ) { V a → (
// vec_push [?H] y a ) … }`, a an option of a type with no copy: the enum
// releases it, and the Vec did as well (AGORA-1887).
// map: §7.6 | A2 | rejected | - | the enum in the temporary releases the payload
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: | EN { V ? H W i }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ mken i n → EN { ^ @ EN { V @ ?H { T ( mkh n ) } } }

@ f → i { : ( Vec ? H ) y ( vec_new [? H] ) ?? ( mken 1 ) { V a → { ( vec_push [? H] y a ) } W k → {} } ^ ( vec_len [? H] y ) }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
