// second_name_given_an_element_that_cannot_be_copied_by_an_assignment_handed_to_a_sink_parameter: `: ~ D w w2  ? c { = w . xs k } {}`, D with a `% Drop` of its own, then `w` handed to a `sink`: on the runs `c` holds, the slice keeps the value
// Closed (AGORA-1508): refused; a D cannot be copied, and its drop flag, known at run time only, cannot stop the taker.
// main 3986f4e: accepted; the D was released twice.
// map: §7.6 | A1 | rejected | - | AGORA-1508: a second name of a whole value given a slice's element with no copy by `=` on some paths, then handed to a `sink`, is refused
$ `stdlib/core/string.nu`

: D { String q i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

@ mk i n → D { ^ @ D { ( string_from `a string that is long` ) n } }

@ eat sink D a → i { ^ . a n }

@ main → i {
    : [D xs [D | ( mk 1 ) ( mk 2 )]
    : D w2 ( mk 3 )
    : ~ D w w2
    : i k 0
    ? == . w n 3 { = w . xs k } {}
    ( nurl_println_int ( eat w ) )
    ^ 0
}
