$ `stdlib/core/string.nu`

: W { String f String g i n }

@ mw i n → W { ^ @ W { ( string_from `a text long enough for the heap` ) ( string_from `another text long enough for it` ) n } }

@ f sink W w → ?String { ^ @ ?String { T . w f } }

@ main → i { : ?String x ( f ( mw 1 ) ) ^ ?? x { T s → - ( string_len s ) 31 F → 1 } }
