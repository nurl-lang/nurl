// AGORA-1581: 'renew' releases 'm''s value when 'g' runs, and 'q' is read after.
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ renew inout String x → v { = x ( mk ) }

@ show String x → v { ( nurl_println ( string_data x ) ) }

@ main → i {
    : ~ String m ( mk )
    ? T {
        : String q m
        : ( @ v ) g \ → v { ( renew m ) }
        ( g )
        ( show q )
    } {}
    ^ 0
}
