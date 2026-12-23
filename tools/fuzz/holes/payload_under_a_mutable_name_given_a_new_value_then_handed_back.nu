// payload_under_a_mutable_name_given_a_new_value_then_handed_back: `?? o { T x → { : ~ H y x  = y ( mkh 7 )  ^ y } … }`, o a parameter its caller keeps: the function said "lent", and the new value was released by no one.
// On every run and on some, by the name itself and by a second one.
// map: §7.6 | A2 | runs-clean | - | AGORA-1502: a `: ~` name of a payload answers by what it holds when it is handed back
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H r → v { ( nurl_print `drop ` ) ( nurl_println_int . r n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `a text long enough for a block of its own` ) } }

@ always ? H o → H { ?? o { T x → { : ~ H y x = y ( mkh 7 ) ^ y } F → { ^ ( mkh 3 ) } } }

@ sometimes ? H o b c → H { ?? o { T x → { : ~ H y x ? c { = y ( mkh 8 ) } {} ^ y } F → { ^ ( mkh 3 ) } } }

@ second ? H o → H { ?? o { T x → { : ~ H y x = y ( mkh 9 ) : H z y ^ z } F → { ^ ( mkh 3 ) } } }

@ second_sometimes ? H o b c → H { ?? o { T x → { : ~ H y x ? c { = y ( mkh 10 ) } {} : H z y ^ z } F → { ^ ( mkh 3 ) } } }

@ main → i {
    : ?H o @ ?H { T ( mkh 1 ) }
    { : H r ( always o ) ( nurl_println_int . r n ) }
    { : H r ( sometimes o T ) ( nurl_println_int . r n ) }
    { : H r ( sometimes o F ) ( nurl_println_int . r n ) }
    { : H r ( second o ) ( nurl_println_int . r n ) }
    { : H r ( second_sometimes o T ) ( nurl_println_int . r n ) }
    { : H r ( second_sometimes o F ) ( nurl_println_int . r n ) }
    ^ 0
}
