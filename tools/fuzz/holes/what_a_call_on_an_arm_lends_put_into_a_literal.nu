// what_a_call_on_an_arm_lends_put_into_a_literal: an arm that is a call handing
// its argument back lends it: the literal owned it beside `a` (AGORA-1518).
// map: §2.2, §7.6 | A2 | rejected | - | …nor what a call on an arm lends
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ same H h → H { ^ h }

@ f b c → i { : H a ( mkh 1 ) : G g @ G { ? c ( same a ) ( mkh 2 ) 1 } ^ + . . g f n . a n }
