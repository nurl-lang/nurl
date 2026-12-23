$ `stdlib/core/string.nu`

: W { i n ? ? String o String s }

@ mk String t → W { ^ @ W { 1 @ ?? String { F } t } }

@ main → i { : W w ( mk ( string_from `a long string on the heap` ) ) ( nurl_println_int + . w n ( string_len . w s ) ) ^ 0 }
