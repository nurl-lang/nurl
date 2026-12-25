// name_given_one_of_two_owners_returned_in_a_literal_runs_clean: `= v ? c a o
// ^ @ B { v 1 }`: whichever of the two owners the name holds the value of
// gives it up, in a struct, one inside another or an enum as in an option.
// Left to its owner, it was released under the literal (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | whichever owner the name holds the value of gives it up
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

: B { H f i k }
: BB { B b i k }
: | E { Full H Num i }

@ one b c → B { : ~ H a ( mkh 1 ) : ~ H v ( mkh 2 ) = v ? c a a ^ @ B { v 1 } }

@ two b c → B { : ~ H a ( mkh 1 ) : ~ H o ( mkh 2 ) : ~ H v ( mkh 3 ) = v ? c a o ^ @ B { v 1 } }

@ taken b c sink H p → B { : ~ H a ( mkh 1 ) : ~ H v ( mkh 2 ) = v ? c a p ^ @ B { v 1 } }

@ inner b c → BB { : ~ H a ( mkh 1 ) : ~ H o ( mkh 2 ) : ~ H v ( mkh 3 ) = v ? c a o ^ @ BB { @ B { v 1 } 2 } }

@ variant b c → E { : ~ H a ( mkh 1 ) : ~ H o ( mkh 2 ) : ~ H v ( mkh 3 ) = v ? c a o ^ @ E { Full v } }

@ sometimes b c → B { : ~ H a ( mkh 1 ) : ~ H v a ? c { = v ( mkh 2 ) } {} ^ @ B { v 1 } }

@ each b c → v {
    : B x ( one c ) ( nurl_println_int ( ush . x f ) )
    : B y ( two c ) ( nurl_println_int ( ush . y f ) )
    : B z ( taken c ( mkh 5 ) ) ( nurl_println_int ( ush . z f ) )
    : BB u ( inner c ) ( nurl_println_int ( ush . . u b f ) )
    : E e ( variant c ) ( nurl_println_int ?? e { Full h → ( ush h ) Num i → i } )
    : B w ( sometimes c ) ( nurl_println_int ( ush . w f ) )
}

@ main → i { ( each T ) ( each F ) ^ 0 }
