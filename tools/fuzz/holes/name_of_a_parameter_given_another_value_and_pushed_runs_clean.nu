// name_of_a_parameter_given_another_value_and_pushed_runs_clean: a `: ~` name
// of a parameter with no copy borrows the caller's value. Given a value of
// its own, it is that one's; given the parameter again, the parameter's. It
// took the parameter's drop flag instead: the value was released while the
// parameter went on reading it, or leaked (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | a name of a parameter borrows, whatever it was given in between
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

@ own H a → i { : ~ H v a = v ( mkh 3 ) : i r ( ush a ) : ( Vec H ) y ( vec_new [H] ) ( vec_push [H] y v ) ^ + r ( vec_len [H] y ) }

@ back H a → i { : ~ H v a = v ( mkh 3 ) = v a : ( Vec H ) y ( vec_new [H] ) ( vec_push [H] y v ) ^ ( vec_len [H] y ) }

@ same H a → i { : ~ H v a = v a : ( Vec H ) y ( vec_new [H] ) ( vec_push [H] y v ) ^ ( vec_len [H] y ) }

@ some H a b c → i { : ~ H v a ? c { = v ( mkh 3 ) } {} : i r ( ush v ) : i k ( ush a ) ? c { : ( Vec H ) y ( vec_new [H] ) ( vec_push [H] y a ) } {} ^ + r k }

@ opt ? H a → i { : ~ ? H v a = v ( mko 3 ) : i r ( uso a ) : ( Vec ? H ) y ( vec_new [? H] ) ( vec_push [? H] y v ) ^ + r ( vec_len [? H] y ) }

@ main → i {
    ( nurl_println_int ( own ( mkh 1 ) ) )
    ( nurl_println_int ( back ( mkh 1 ) ) )
    ( nurl_println_int ( same ( mkh 1 ) ) )
    ( nurl_println_int ( some ( mkh 1 ) T ) )
    ( nurl_println_int ( some ( mkh 1 ) F ) )
    ( nurl_println_int ( opt ( mko 1 ) ) )
    : H p ( mkh 2 )
    ( nurl_println_int + ( own p ) ( ush p ) )
    ^ 0
}
