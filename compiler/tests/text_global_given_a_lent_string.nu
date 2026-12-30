// text_global_given_a_lent_string.nu — safe code may give a string global what
// a call only ever lends: a literal, whichever of the two comes first in the
// file, and a text of a pool that raw code keeps for the whole run. Asked at
// the end of the module, when what the call hands back is known.
$ `stdlib/core/string.nu`

: ~ s g_text ``

@ name_of i n → s { ^ ? == n 0 `none` ? == n 1 `one` `many` }

@ first i n → v { = g_text ( name_of n ) }

@ second i n → v { = g_text ( later n ) }

@ later i n → s { ^ ? == n 0 `NONE` `SOME` }

// Two texts for the whole run, by their length's last bit.
: ~ i g_even 0
: ~ i g_odd 0

// SAFETY: what it hands back is one of two blocks it made and never frees.
unsafe @ pooled s v → s {
    : i n ( nurl_str_len v )
    : i had ? == 0 % n 2 g_even g_odd
    ? != had 0 { ^ # s had } {}
    : s c ( nurl_alloc + n 1 )
    ( nurl_memcpy c v + n 1 )
    ? == 0 % n 2 { = g_even # i c } { = g_odd # i c }
    ^ # s # i c
}

@ keep s v → v { = g_text ( pooled v ) }

@ main → i {
    ( first 0 ) ( nurl_println g_text )
    ( first 2 ) ( nurl_println g_text )
    ( second 1 ) ( nurl_println g_text )
    : ~ i k 0
    ~ < k 3 {
        ( keep ( nurl_str_cat `text ` ( nurl_str_int k ) ) )
        ( nurl_println g_text )
        = k + k 1
    }
    ( keep `odd` )
    ( nurl_println g_text )
    ^ 0
}
