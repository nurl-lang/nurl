// option_payload_of_an_enum_in_a_temporary_kept_by_a_generic: `( keep [?H] a
// )`, keep a generic that pushes what it is given: the same through a callee
// compiled later (AGORA-1887).
// map: §7.6 | A2 | rejected | - | the enum in the temporary releases the payload
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: | EN { V ? H W i }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ mken i n → EN { ^ @ EN { V @ ?H { T ( mkh n ) } } }

@ keep [A] A x → i { : ( Vec A ) v ( vec_new [A] ) ( vec_push [A] v x ) ^ ( vec_len [A] v ) }

@ f → i { ?? ( mken 1 ) { V a → { ^ ( keep [? H] { a } ) } W k → { ^ k } } }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
