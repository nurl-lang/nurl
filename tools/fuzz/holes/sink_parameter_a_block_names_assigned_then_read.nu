// sink_parameter_a_block_names_assigned_then_read: `= z { a }` moves `a`, a `sink`
// parameter, into `z` as `= z a` does. Given another value, `z` releases it, and
// `a` is read after.
// map: §2.2 | A2 | rejected | - | the block hid the move: use after free, in v0.105.0 too (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ g sink H a → i {
    : ~ H z ( mk 7 )
    = z { a }
    = z ( mk 8 )
    ^ + ( see z ) ( see a )
}

@ f b c → i { ^ ( g ( mk ? c 1 2 ) ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
