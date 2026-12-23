// closure_that_hands_on_a_captured_field_with_no_copy: AGORA-1492: `: H x . r h  : ( @ i ) g \ → i { ^ ( eat x ) }`, H with a destructor and no copy
// The closure handed on what `r` still holds: a use after free. `( eat x )` alone was refused.
// map: §7.5 | A2 | rejected | - | AGORA-1492: a closure that hands a captured view of a field with no copy to a `sink`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

: R { H h i k }

@ mkr → R { ^ @ R { ( mkh 1 ) 1 } }

@ f → i { : R r ( mkr ) : H x . r h : ( @ i ) g \ → i { ^ ( eat x ) } ^ ( g ) }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
