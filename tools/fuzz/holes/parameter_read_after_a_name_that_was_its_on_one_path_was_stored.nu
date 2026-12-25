// parameter_read_after_a_name_that_was_its_on_one_path_was_stored: …nor the
// function its parameter: the field has it (AGORA-1804).
// map: §2.2, §7.6 | A2 | rejected | - | what takes such a name takes the parameter with it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

: B { H f i k }

@ f inout B e H a b c → i { : ~ H r ( mkh 9 ) ? c { = r a } {} = . e f r ^ ( ush a ) }

@ main → i { : ~ B e @ B { ( mkh 5 ) 1 } ( nurl_println_int ( f e ( mkh 1 ) > ( nurl_argc ) 0 ) ) ^ 0 }
