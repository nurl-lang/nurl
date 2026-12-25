// payload_a_block_names_given_to_a_sink: `( eat { a } )`, `a` an enum's payload with no
// copy. The enum keeps it and releases it, so the block is refused as `a` is.
// map: §2.2 | rust | rejected | - | only the name was refused; pushed through a block it was released twice in v0.105.0 too (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

: | E { V H W i }

@ mke i n → E { ^ @ E { V ( mk n ) } }

@ f b c → i { ?? ( mke 1 ) { V a → { ^ ( eat { a } ) } W a → { ^ a } } }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
