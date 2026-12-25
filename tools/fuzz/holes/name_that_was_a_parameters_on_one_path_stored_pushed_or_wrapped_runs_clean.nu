// name_that_was_a_parameters_on_one_path_stored_pushed_or_wrapped_runs_clean:
// `: ~ H r ( mk )  ? c { = r a } {}`, a a parameter: a field, a push and a
// literal take the parameter's value on the path of the `=` and the name's
// own on the other, and the function releases what was not taken
// (AGORA-1804).
// map: §2.2, §7.6 | A2 | runs-clean | - | what takes such a name takes the parameter with it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

: B { H f i k }

@ stored inout B e H a b c → v { : ~ H r ( mkh 9 ) ? c { = r a } {} = . e f r }

@ wrapped H a b c → B { : ~ H r ( mkh 9 ) ? c { = r a } {} ^ @ B { r 1 } }

@ pushed H a b c → i { : ~ H r ( mkh 9 ) ? c { = r a } {} : ( Vec H ) y ( vec_new [H] ) ( vec_push [H] y r ) ^ ( ush ( vec_at [H] y 0 ) ) }

@ each b c → v {
    : ~ B e @ B { ( mkh 5 ) 1 }
    ( stored e ( mkh 1 ) c )
    ( nurl_println_int ( ush . e f ) )
    : B w ( wrapped ( mkh 2 ) c )
    ( nurl_println_int ( ush . w f ) )
    ( nurl_println_int ( pushed ( mkh 3 ) c ) )
}

@ main → i { ( each T ) ( each F ) ^ 0 }
