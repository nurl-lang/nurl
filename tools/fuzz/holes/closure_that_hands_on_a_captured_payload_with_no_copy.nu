// closure_that_hands_on_a_captured_payload_with_no_copy: AGORA-1492: `?? o { T x → { : ( @ i ) g \ → i { ^ ( eat x ) } ^ ( g ) } … }`, a payload with a destructor and no copy
// The closure handed on the payload and `o` dropped it again: a use after free.
// map: §7.5 | A2 | rejected | - | AGORA-1492: a closure that hands a captured payload with no copy to a `sink`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ f → i { : ?H o @ ?H { T ( mkh 1 ) } ?? o { T x → { : ( @ i ) g \ → i { ^ ( eat x ) } ^ ( g ) } F → { ^ 0 } } }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
