// field_of_a_lent_parameter_replaced_through_a_second_name: `p` stays its caller's, `j`
// is a second name of it, and mem_replace would take a field out of it.
// map: §2.4 | A2 | rejected | - | released twice, in v0.105.0 too (AGORA-1503)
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

@ g Job p → i { : ~ Job j p : H old ( mem_replace [H] . j w ( mk 9 ) ) ^ ( num j ) }

@ f b c → i { : Job a ( mkj ? c 1 2 ) ^ + ( g a ) ( num a ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
