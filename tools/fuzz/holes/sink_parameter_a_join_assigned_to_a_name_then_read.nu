// sink_parameter_a_join_assigned_to_a_name_then_read: `= z ? c p ( mk 2 )` moves the
// `sink` parameter `p` into `z` where the arm names it, as `? c { = z p } {}` does.
// `z` is given another value, which releases that one, and `p` is read.
// map: §2.2, §2.4 | A2 | rejected | - | `p` was read after its destructor had run, in v0.105.0 too (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ g b c sink H p → i {
    : ~ H z ( mk 7 )
    = z ? c p ( mk 2 )
    = z ( mk 8 )
    ^ + ( see p ) ( see z )
}

@ f b c → i { ^ ( g c ( mk 1 ) ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
