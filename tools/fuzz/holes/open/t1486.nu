$ `stdlib/core/string.nu`

: P { i n ? String f }

@ mkp → P { ^ @ P { 1 @ ?String { T ( string_from `a text long enough for a block` ) } } }

@ ol ? String x → i { ?? x { T t → { ^ ( string_len t ) } F → { ^ 0 } } }

@ main → i { : ~ i n 0 ~ < n 3 { ( nurl_println_int ( ol . ( mkp ) f ) ) = n + n 1 } ^ 0 }
