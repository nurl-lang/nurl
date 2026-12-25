// sink_parameter_read_after_it_was_given_to_its_second_name: `= v p` moves `p`'s
// value into `v`, which borrowed it until then, and the second one reads `p` again.
// map: §2.4 | A2 | rejected | - | the second assignment released the value it stored (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ g sink H p → i {
    : ~ H v p
    = v p
    = v p
    ^ ( see v )
}

@ f b c → i { ^ ( g ( mk ? c 1 2 ) ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
