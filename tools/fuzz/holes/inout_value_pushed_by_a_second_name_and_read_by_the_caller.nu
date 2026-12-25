// inout_value_pushed_by_a_second_name_and_read_by_the_caller: a function that
// pushes the value of its `inout` parameter under a second name has taken it:
// the caller may not read its binding after the call (AGORA-1844).
// map: §2.4, §7.6 | A2 | rejected | - | the place is empty until it is given a valuetaken by any name, it is taken
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ f inout H a → i { : ~ H v ( mkh 9 ) = v a : H z v : ( Vec H ) y ( vec_new [H] ) ( vec_push [H] y z ) ^ ( vec_len [H] y ) }

@ main → i { : ~ H p ( mkh 1 ) ( nurl_println_int ( f p ) ) ( nurl_println_int ( ush p ) ) ^ 0 }
