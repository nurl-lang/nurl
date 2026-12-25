// element_given_to_a_name_on_one_path_handed_back_in_a_literal: `~ s v { ? c
// { = r s } {} }  ^ @ B { r 1 }`, v a parameter: on the runs c holds the
// value is an element, which v keeps, on the others r's own, and the literal
// owned it on both (AGORA-1804).
// map: §7.6 | A2 | rejected | - | a returned literal owns its fields on every run
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

: B { H f i k }

@ g ( Vec H ) v b c → B {
    : ~ H r ( mkh 9 )
    ~ s v { ? c { = r s } {} }
    ^ @ B { r 1 }
}

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mkh 1 ) )
    { : B z ( g v > ( nurl_argc ) 0 ) ( nurl_println_int ( ush . z f ) ) }
    ( nurl_println_int ( ush ( vec_at [H] v 0 ) ) )
    ^ 0
}
