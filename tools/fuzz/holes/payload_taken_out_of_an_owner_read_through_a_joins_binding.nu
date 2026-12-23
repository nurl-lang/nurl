// payload_taken_out_of_an_owner_read_through_a_joins_binding: where the '?' selected
// 'm', 'e' shows the text the arm gave away.
// map: §2.1 | A3 | rejected | - | a payload an arm gave to a 'sink' is not read through the binding of a '?' that selected the option (AGORA-1504)
$ `stdlib/core/string.nu`

@ text → ?String { ^ @ ?String { T ( string_from `a text of its own, long enough` ) } }

@ eat sink String x → v {}

@ show ? String x → v { ?? x { T s → { ( nurl_println ( string_data s ) ) } F → {} } }

@ f b c → v {
    : ~ ? String m ( text )
    ? T {
        : ?String e ? c m ( text )
        ?? m { T s → { ( eat s ) } F → {} }
        ( show e )
    } {}
}

@ main → i { ( f T ) ^ 0 }
