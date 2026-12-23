$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ grow String a s v → i { ( string_push_str a ` and a good deal more of it, so that the buffer has to grow and move away` ) ^ ( nurl_str_len v ) }

@ f b c → i {
    : ~ String y ( mk )
    : ~ String k y
    ? c { = k ( mk ) } {}
    : s v ( string_data y )
    ^ ( grow k v )
}

@ main → i { ( nurl_println_int + ( f F ) ( f T ) ) ^ 0 }
