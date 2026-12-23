$ `stdlib/core/string.nu`

@ mix s x → s { ? > ( nurl_str_len x ) 2 { ^ x } {} ^ ( nurl_str_cat x `quite a long string` ) }

@ g s x → s { : s k ( mix x ) ^ ? == 0 ( nurl_str_len k ) `1` k }

@ main → i { ( nurl_println ( g `a` ) ) ( nurl_println ( g `abcd` ) ) ^ 0 }
