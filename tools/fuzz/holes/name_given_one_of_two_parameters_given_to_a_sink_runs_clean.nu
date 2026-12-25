// name_given_one_of_two_parameters_given_to_a_sink_runs_clean: `= v ? c a o :
// H z v  ( eat z )`, a and o parameters: the function takes both over, gives
// one away and releases the other. It released both, one of them under the
// callee. So does a name given a parameter on one path only (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | the function takes both over and releases the one it did not give away
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ mko i n → ?H { ^ @ ?H { T ( mkh n ) } }

@ uso ? H h → i { ^ ?? h { T q → ( ush q ) F → 0 } }

@ eato sink ? H h → i { ^ ( uso h ) }

@ joined b c H a H o → i { : ~ H v ( mkh 9 ) = v ? c a o : H z v ^ ( eath z ) }

@ pushed b c ? H a ? H o → i { : ~ ? H v ( mko 9 ) = v ? c a o : ( Vec ? H ) y ( vec_new [? H] ) ( vec_push [? H] y v ) ^ ( vec_len [? H] y ) }

@ onone H a b c → i { : ~ H v ( mkh 9 ) ? c { = v a } {} ^ ( eath v ) }

@ through H a b c → i { : i r ( onone a c ) ^ r }

@ lent H a b c → H { : ~ H v ( mkh 9 ) ? c { = v a } {} : H z v ^ z }

@ each b c → v {
    ( nurl_println_int ( joined c ( mkh 1 ) ( mkh 2 ) ) )
    ( nurl_println_int ( pushed c ( mko 1 ) ( mko 2 ) ) )
    ( nurl_println_int ( through ( mkh 3 ) c ) )
    : H p ( mkh 4 )
    : H z ( lent p c )
    ( nurl_println_int + ( ush z ) ( ush p ) )
}

@ main → i { ( each T ) ( each F ) ^ 0 }
