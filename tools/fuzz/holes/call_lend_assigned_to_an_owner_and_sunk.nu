// call_lend_assigned_to_an_owner_and_sunk: `b` is what `pick` lends of `a` on some
// runs. An owner given it by `=` holds that lend, and a `sink` would release it
// under `a`.
// map: §2.2, §2.6 | A2 | rejected | - | refused for `b` itself; assigned to `v` first, use after free in v0.105.0 too (AGORA-1503)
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
    : ~ H v ( mk 9 )
    = v b
    : i r ( eat v )
    = a ( mk 3 )
    ^ + r ( see a )
}

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
