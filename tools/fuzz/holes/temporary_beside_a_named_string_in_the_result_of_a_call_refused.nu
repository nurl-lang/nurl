// temporary_beside_a_named_string_in_the_result_of_a_call_refused: a function puts its two parameters into one struct; one argument is a temporary with a destructor, the other a String by name
// The result's destructor released the String, which its owner then read (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: a result that is owned in part and lent in part can be neither released nor left alone, whether the lent part could be copied or not
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { H f }

: Q { B h String s }

@ mk i n → H { ^ @ H { n } }

@ tag B a String s → Q { ^ @ Q { a s } }

@ num Q x → i { ^ . . . x h f n }

@ main → i {
    : String t ( string_from `a text that is long enough` )
    : i x ( num ( tag @ B { ( mk 5 ) } t ) )
    ( nurl_println_int + x ( string_len t ) )
    ^ 0
}
