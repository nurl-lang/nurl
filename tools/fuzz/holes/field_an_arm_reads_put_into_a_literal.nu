// field_an_arm_reads_put_into_a_literal: an arm that reads a field lends it: a
// literal owned it beside the struct, and both released it (AGORA-1518).
// map: §2.2, §7.6 | A2 | rejected | - | a part its owner keeps cannot go, there is no copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ f b c → i { : G w @ G { ( mkh 1 ) 1 } : G g @ G { ? c . w f ( mkh 2 ) 1 } ^ . . g f n }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
