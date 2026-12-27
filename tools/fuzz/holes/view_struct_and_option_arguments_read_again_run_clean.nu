// A struct and an option that view a string, read as an argument and again by a later one, or given
// a new value there while the string lives on. Beside AGORA-1926: reading one moves nothing.
// map: §2.10, §2.13 | A3 | runs-clean | - | a value that owns nothing is copied where an argument or a field reads it
$ `stdlib/core/string.nu`

: W { s v i n }

: P { W w i k }

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ show W w i k → v { ( nurl_println_int + + k . w n ( nurl_str_len . w v ) ) }

@ opt ? s o i k → v { ( nurl_println_int ?? o { T v → + k ( nurl_str_len v ) F → k } ) }

@ main → i {
    : ~ s m ( mk `one` )
    : ~ W w @ W { m 1 }
    : P p @ P { w { ( show w 2 ) 3 } }
    ( show . p w 1 )
    ( show w { = w @ W { `lit` 2 } 4 } )
    : ~ ? s o @ ?s { T m }
    ( opt o { ( opt o 1 ) 2 } )
    ( opt o { = o @ ?s { F } 4 } )
    ( opt o 5 )
    ^ 0
}
