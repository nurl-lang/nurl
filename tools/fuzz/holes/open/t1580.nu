// AGORA-1580: where 'c' holds, 'e' has 'm''s value, 'eat' releases it, and 'm' is read after.
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ eat sink String x → v {}

@ show String x → v { ( nurl_println ( string_data x ) ) }

@ f b c → v {
    : ~ String m ( mk )
    ? T {
        : String e ? c m ( mk )
        ( eat e )
        ( show m )
    } {}
}

@ main → i { ( f T ) ^ 0 }
