// argument_read_after_a_name_that_was_its_on_one_path_was_wrapped: …so the
// caller may not read its argument after the call: the literal has it
// (AGORA-1804).
// map: §2.2, §7.6 | A2 | rejected | - | what takes such a name takes the parameter with it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

: B { H f i k }

@ f H a b c → B { : ~ H r ( mkh 9 ) ? c { = r a } {} ^ @ B { r 1 } }

@ main → i {
    : H a ( mkh 1 )
    { : B e ( f a > ( nurl_argc ) 0 ) }
    ( nurl_println_int ( ush a ) )
    ^ 0
}
