// call_lend_assigned_to_a_name_and_pushed: `b` is what `pick` lends of `a` on some
// runs. Assigned to `v` it is that lend still, and a push would keep it.
// map: §2.2, §2.6 | rust | rejected | - | refused for `b`, and for a name bound to it; not for one it was assigned to (AGORA-1503)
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
    : ~ H a ( mk 1 )
    : H b ( pick c a )
    : ~ H v a
    = v b
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y v )
    = a ( mk 3 )
    ^ ( see ( vec_at [H] y 0 ) )
}

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
