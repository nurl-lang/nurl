// binding_given_a_lend_that_cannot_be_copied_by_an_assignment_handed_to_a_sink_parameter: `: ~ D w ( mk )  ? c { = w . h d } {}`, D with a `% Drop` of its own, then handed to a `sink`: on the runs `c` holds, `h` keeps the value
// Closed (AGORA-1508): refused; a D cannot be copied, and its drop flag, known at run time only, cannot stop the taker.
// main 3986f4e: accepted; the D was released twice.
// map: §7.6 | A1 | rejected | - | AGORA-1508: a `: ~` binding given a lend with no copy by `=` on some paths, then handed to a `sink`, is refused
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { String q i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

: H { D d i n }

@ mk i n → D { ^ @ D { ( string_from `a string that is long` ) n } }

@ eat sink D a → i { ^ . a n }

@ main → i {
    : H h @ H { ( mk 1 ) 7 }
    : ~ H hf @ H { ( mk 2 ) 8 }
    : ( Vec D ) kp ( vec_new [D] )
    : ~ D w ( mk 3 )
    ? == . h n 7 { = w . h d } {}
    ( nurl_println_int ( eat w ) )
    ( nurl_println_int + . hf n ( vec_len [D] kp ) )
    ^ 0
}
