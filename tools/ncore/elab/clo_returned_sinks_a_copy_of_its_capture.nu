// clo_returned_sinks_a_copy_of_its_capture: AGORA-1054. A closure returned
// where it is made owns its capture in its environment (CORE_VF_ENVOWN);
// its body hands the capture to a `sink`, which nurlc hands a copy: the
// environment keeps it for the next call. A2's term: a copy loop into a
// fresh `Vec`, handed to the sink.
$ `stdlib/core/string.nu`

@ eat sink String s → i { ^ ( string_len s ) }

@ cap → ( @ i ) {
    : String x ( string_from `a String local long enough for the heap` )
    ^ \ → i { ^ ( eat x ) }
}

@ main → i {
    : ( @ i ) c ( cap )
    ( nurl_println_int ( c ) )
    ( nurl_println_int ( c ) )
    ^ 0
}
