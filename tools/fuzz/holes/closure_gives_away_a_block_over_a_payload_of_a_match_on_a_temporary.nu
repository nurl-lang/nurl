// closure_gives_away_a_block_over_a_payload_of_a_match_on_a_temporary: the
// closure captures `: H z { a }`, a block that ends in what the arm borrows
// (AGORA-1883).
// map: §2.11 | A2 | rejected | - | the enum in the temporary releases the payload
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: | EN { V H W i }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ mken i n → EN { ^ @ EN { V ( mkh n ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ f → i { ?? ( mken 1 ) { V a → { : H z { a } : ( @ i ) g \ → i { ^ ( eath z ) } ^ ( g ) } W k → { ^ k } } }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
