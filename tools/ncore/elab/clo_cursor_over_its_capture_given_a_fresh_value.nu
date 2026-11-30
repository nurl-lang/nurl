// clo_cursor_over_its_capture_given_a_fresh_value: AGORA-1054. A `: ~`
// cursor over a closure's capture is given a value of its own and handed
// to a `sink`: from that `assign` on the cursor owns what it was given,
// and the capture stays as it was (the AGORA-1009 split, the capture read
// as a parameter the code does not take). Run twice.
$ `stdlib/core/string.nu`

@ eat sink String s → i { ^ ( string_len s ) }

@ main → i {
    : String x ( string_from `a captured string long enough for the heap buffer` )
    : ( @ i ) c \ → i { : ~ String y x = y ( string_from `a fresh string made in the body, long enough` ) ^ ( eat y ) }
    ( nurl_println_int ( c ) )
    ( nurl_println_int ( c ) )
    ^ 0
}
