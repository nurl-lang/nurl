// parameter_an_arm_names_put_into_a_field: an arm that names a parameter the
// function only reads lends it: a field store owned it beside the caller
// (AGORA-1518).
// map: §2.2, §7.6 | A2 | rejected | - | …nor a parameter the caller keeps
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ g H p b c → i { : ~ G g @ G { ( mkh 9 ) 1 } = . g f ? c p ( mkh 2 ) ^ . . g f n }

@ f b c → i { : H p ( mkh 1 ) ^ + ( g p c ) . p n }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
