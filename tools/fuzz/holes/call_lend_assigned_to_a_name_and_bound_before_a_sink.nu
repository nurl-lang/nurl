// call_lend_assigned_to_a_name_and_bound_before_a_sink: `= v b`, `b` what a call may lend out of
// `a`; `: H z v`, and `z` goes to a `sink`.
// map: §2.2 | A2 | rejected | - | released twice, in v0.105.0 too for most types (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ pick b c H x → H { ? c { ^ x } {} ^ ( mk 5 ) }

@ f b c → i {
    : H a ( mk 1 )
    : H b ( pick c a )
    : ~ H v ( mk 3 )
    = v b
    : H z v
    ^ ( eat z )
}

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
