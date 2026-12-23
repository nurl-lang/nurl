$ `stdlib/core/string.nu`

@ f s x → s { ^ ( nurl_str_cat x `quite a long string` ) }

@ g b c → v { ? c { ( f `a` ) } {} ( f `b` ) ( nurl_println `ok` ) }

@ main → i { ( g T ) ( g F ) ^ 0 }
