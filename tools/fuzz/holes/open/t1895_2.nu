$ `stdlib/core/string.nu`

: W { ( @ i ) f i n }

@ mk i n → ( @ i ) { : String t ( string_from `a text long enough for the heap` ) ^ \ → i { ^ + n ( string_len t ) } }

@ us W w → i { : ( @ i ) g . w f ^ ( g ) }

@ main → i {
    : ~ W w @ W { ( mk 1 ) 1 }
    ^ - ( us @ W { . w f 1 } ) 32
}
