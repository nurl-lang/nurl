// (AGORA-1105) A String a forwarder lends back, read after its source was
// handed to a sink: the result is a view of the source, so the read is of
// released memory. Refused.
$ `stdlib/core/string.nu`

@ fwd String x → String { ^ x }

@ eat sink String s → i { ^ ( string_len s ) }

@ main → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String r ( fwd s )
    : i n ( eat s )
    ^ + n ( string_len r )
}
