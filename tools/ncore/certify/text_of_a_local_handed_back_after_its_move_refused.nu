// (AGORA-1669) The local was given away before its text is copied out.
$ `stdlib/core/string.nu`

@ eat sink String z → i { ^ ( string_len z ) }

@ plain → s {
    : String x ( string_from `text of a local` )
    : i n ( eat x )
    ^ ( string_data x )
}

@ main → i { ^ ( nurl_str_len ( plain ) ) }
