// `either` hands back its argument, or a value of its own that views its own
// text: that view is of the result, and ends when the result is given another
// value (AGORA-1842).
$ `stdlib/core/string.nu`

: V { String t s v }

@ mk i n → V { : String t ( string_from ( nurl_str_int n ) ) : s v ( string_data t ) ^ @ V { t v } }

@ either V x b c → V { ? c { ^ x } {} ^ ( mk 5 ) }

@ main → i {
    : V a ( mk 1 )
    : ~ V r ( either a F )
    : s p . r v
    = r ( mk 44 )
    ( nurl_println p )
    ^ 0
}
