// owner_an_arm_names_put_into_a_literal_runs_clean: a literal's field given `? c
// a ( mkh 2 )`: `a` kept its value on the runs the arm selected it, and the
// literal released it too (AGORA-1518).
// map: §2.2, §7.6 | A2 | runs-clean | - | an owner an arm names, given to a literal's field, moves there on that path
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ f b c → i { : H a ( mkh 1 ) : G g @ G { ? c a ( mkh 2 ) 1 } ^ . . g f n }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
