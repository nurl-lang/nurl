// owner_read_after_a_field_was_replaced_in_a_second_name: `a`'s field left through
// `j`, a second name of it, and `a` is read after: the value moved to `j` at that
// call.
// map: §2.4 | A2 | rejected | - | `a` was read, and released, with what had been taken out (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

: Job { H w String s i k }

@ mkj i n → Job { ^ @ Job { ( mk n ) ( string_from `a name that is long enough` ) 0 } }

@ num Job j → i { ^ + ( see . j w ) - ( string_len . j s ) 26 }

@ f b c → i {
    : Job a ( mkj 1 )
    : ~ Job j a
    { : H old ( mem_replace [H] . j w ( mk 9 ) ) }
    ^ + ( num j ) ( num a )
}

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
