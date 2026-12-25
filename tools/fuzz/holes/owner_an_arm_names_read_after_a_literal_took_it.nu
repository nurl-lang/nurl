// owner_an_arm_names_read_after_a_literal_took_it: `a` is read after a literal
// took it on the runs an arm selected it: moved on some paths (AGORA-1518).
// map: §2.2, §2.4 | A2 | rejected | - | …and is moved on some paths from there on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ f b c → i { : H a ( mkh 1 ) : G g @ G { ? c a ( mkh 2 ) 1 } ^ + . . g f n . a n }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
