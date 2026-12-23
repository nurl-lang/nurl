$ `stdlib/core/string.nu`

: Q { String s i n }
: W { Q q i i }

@ mks i n → String { : ~ String v ( string_from `payload long enough for the heap ` ) ( string_push_int v n ) ^ v }

@ lq W w → Q { ^ . w q }

@ take i n → String { : W w @ W { @ Q { ( mks n ) n } n } ^ . ( lq w ) s }

@ main → i { : String x ( take 7 ) ( nurl_println ( string_data x ) ) ^ 0 }
