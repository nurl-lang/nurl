// owner_an_arm_names_put_into_a_field_runs_clean: the same with a field store,
// `= . g f ? c a ( mkh 2 )` (AGORA-1518).
// map: §2.2, §7.6 | A2 | runs-clean | - | …and to a field store
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ f b c → i { : H a ( mkh 1 ) : ~ G g @ G { ( mkh 9 ) 1 } = . g f ? c a ( mkh 2 ) ^ . . g f n }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
