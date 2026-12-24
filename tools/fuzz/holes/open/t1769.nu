// right: refused, or stopped: no arm is for 3
$ `stdlib/core/string.nu`

@ f i e → String { ^ ?? e { 1 → ( string_from `a` ) } }

@ main → i { : String x ( f 3 ) ( nurl_println ( string_data x ) ) ^ 0 }
