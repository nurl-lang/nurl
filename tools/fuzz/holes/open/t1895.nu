$ `stdlib/core/string.nu`

: W { ( @ i ) f i n }

: BB { W b i k }

@ mk i n → ( @ i ) { : String t ( string_from `a text long enough for the heap` ) ^ \ → i { ^ + n ( string_len t ) } }

@ main → i {
    : ~ BB w @ BB { @ W { ( mk 1 ) 1 } 1 }
    = . . w b f ( mk 3 )
    ^ 0
}
