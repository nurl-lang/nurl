// A string that a call was given and may hand back, or a copy made for a `sink s`
// parameter, is released where the callee, a later argument or a later line panics
// (AGORA-1927).
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ at i n i k → i { ? == n k { ( panic `boom` ) } {} ^ n }

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ view s x s y i n → s { ( at n 1 ) ^ ? > n 3 x `lit` }

@ same s x i n → s { ( at n 1 ) ^ x }

@ show s x s y i n → v { ( at n 2 ) ( nurl_println_int + ( nurl_str_len x ) ( nurl_str_len y ) ) }

@ take sink s x s y i n → v { ( at n 2 ) ( nurl_println_int + ( nurl_str_len x ) ( nurl_str_len y ) ) }

@ run s what ( @ v i ) f → v {
    ( nurl_println what )
    : ~ i n 0
    ~ < n 6 { : i m n ?? ( recover \ → v { ( f m ) } ) { T _ → {} F e → ( nurl_println `caught` ) } = n + n 1 }
}

@ main → i {
    ( run `bound` \ i n → v { : s v ( view ( mk `a` ) ( mk `b` ) n ) ( at n 0 ) ( nurl_println_int ( nurl_str_len v ) ) } )
    ( run `whole` \ i n → v { : s v ( same ( mk `a` ) n ) ( at n 0 ) ( nurl_println_int ( nurl_str_len v ) ) } )
    ( run `shown` \ i n → v { ( show ( view ( mk `a` ) `b` n ) ( mk `c` ) ( at n 0 ) ) } )
    ( run `taken` \ i n → v { ( take ( view ( mk `a` ) `b` n ) ( mk `c` ) ( at n 0 ) ) } )
    ( run `literal taken` \ i n → v { ( take `lit` ( mk `c` ) ( at n 0 ) ) } )
    ( run `text taken` \ i n → v { : String t ( string_from `text` ) ( take ( string_data t ) `c` ( at n 0 ) ) } )
    ^ 0
}
