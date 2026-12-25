// join_of_a_sink_parameter_and_a_local_assigned_and_pushed: `= z ? c p b`
// moves `p`, a `sink` parameter, into `z` and only lends it `b`, a local: pushed, `z`
// would give away what `b` still owns.
// map: §2.2, §2.4 | A2 | rejected | - | released twice where the arm named `b`, in v0.105.0 too (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ g b c sink H p → i {
    : H b ( mk 4 )
    : ~ H z ( mk 7 )
    = z ? c p b
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y z )
    ^ ( see ( vec_at [H] y 0 ) )
}

@ f b c → i { ^ ( g c ( mk 1 ) ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
